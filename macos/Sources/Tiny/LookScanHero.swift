import AppKit
import SwiftUI

// A page's own hero on its hub before and during a scan (SH1 to SH4, SH6, SH9; mock
// `dir=b`: `.hero`, `.glow`, `.ticks`, `.on-ring`). The ring stays the
// frame the three pages share (`LookRingHub`'s 140 pt); what rides it is the page's own subject in the page's sidebar tone
// (`Theme.Look.HubTone`): Smart Clean's ring is one tick per place, Large Files keeps its track, Browsers carries the browsers core's
// discovery found. Before a scan the ring is in the tone over a soft still glow; while one runs the ring is neutral and one stretch in
// the tone turns over it (`LookTurningArc`, `LookTurningTicks`: a layer animation, never a redraw per frame). What it draws is
// `ScanHero`'s; nothing here loops or keeps a timer at rest. Hidden from VoiceOver: the hub that holds it speaks.
//
// Public API
//   LookScanHeroRing(hero:lit:mark:)   the hero in the hub's frame; `mark` is the page's glyph, already sized by the hub
//   LookHubTicks(count:)               the ring as ticks: a shape, stroked by its caller
//   LookHubFigure(figure:)             a figure under the hub's title while scanning: the value over its label
//   LookBrowserIcon(path:side:)        a browser's own icon from its installed copy; draws nothing when the copy is gone
//   LookScanHeroLayout                 the hero's sizes, as shares of the mock's 140 px ring
//   ScanHero.Page.tone                 the page's `HubTone`

extension ScanHero.Page {
    var tone: Theme.Look.HubTone {
        switch self {
        case .smartClean: .smartClean
        case .largeFiles: .largeFiles
        case .browsers: .browsers
        case .duplicates: .duplicates
        }
    }
}

enum LookScanHeroLayout {
    /// The hub's ring (`LookRingHub.side`).
    static let side: CGFloat = 140
    /// A browser on the ring: its icon, and the disc in the page's colour that keeps the ring off it (mock `.on-ring`: a 30 px icon in
    /// a 34 px disc with a 2 px rim).
    static let rider: CGFloat = 30, riderDisc: CGFloat = 38
    /// The icon of the browser being read, inside the ring (mock `logo(…, 50)`).
    static let centreIcon: CGFloat = 50
    /// The riders enter after the ring, a step apart, in at most four steps (DESIGN.md `stagger`; mock `.a-pop`).
    static let riderDelay = 0.14, stagger = 0.07, staggerSteps = 3
    /// A hub's block: the ring, the title, a sentence of up to three lines or a figure, the actions and the quiet line, laid out
    /// from the top so the ring and the title keep their place in every state.
    static let blockHeight: CGFloat = 324

    /// The hub's title: one step above a heading (SH10), on one line at the 740 × 600 minimum.
    static let titleStep = TypeScale.Step.title
}

struct LookScanHeroRing<Mark: View>: View {
    let hero: ScanHero
    /// Start Scan is under the pointer: the glow brightens, and nothing else changes (SH6: a tick is data).
    var lit = false
    @ViewBuilder let mark: Mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @Environment(\.windowVisible) private var windowVisible
    /// The idle hub has appeared: the ring with its mark is in, then the riders. Set once; nothing moves after it.
    @State private var entered = false

    var body: some View {
        let tone = hero.page.tone
        let side = LookScanHeroLayout.side
        ZStack {
            ring(tone, side: side)
            centre.foregroundStyle(tone.mark)
        }
        .frame(width: side, height: side)
        .opacity(settled ? 1 : 0).scaleEffect(settled ? 1 : Theme.Motion.pressScale)
        .animation(Theme.Motion.base, value: entered)
        .overlay { riders(side: side) }
        .background { glow(tone) }
        .onAppear { entered = true }
        .accessibilityHidden(true)
    }

    /// The final frame from the first where nothing may move: any stage but rest, Reduce Motion, a hidden window, a scene render.
    private var settled: Bool { entered || hero.stage != .rest || reduceMotion || !playsEntryMotion || !windowVisible }

    @ViewBuilder private func ring(_ tone: Theme.Look.HubTone, side: CGFloat) -> some View {
        switch hero.ring {
        case .track:
            LookProgressRing(share: 0, tone: tone.mark, track: hero.stage == .rest ? tone.track : Theme.Look.track)
                .overlay { if hero.turns { LookTurningArc(tone: tone.mark) } }
        case .ticks(let count):
            let finished = hero.stage == .finished
            LookHubTicks(count: count)
                .stroke(finished ? tone.mark : hero.stage == .rest ? tone.tick : Theme.Look.track,
                        style: StrokeStyle(lineWidth: side * (finished ? LookHubTicks.litWidth : LookHubTicks.width), lineCap: .round))
                .overlay { if hero.turns { LookTurningTicks(count: count, tone: tone.mark) } }
        }
    }

    @ViewBuilder private var centre: some View {
        if case .browser(let path) = hero.centre, LookBrowserIcons.image(at: path) != nil {
            LookBrowserIcon(path: path, side: LookScanHeroLayout.centreIcon)
        } else {
            mark
        }
    }

    /// The browsers on the ring, evenly from 12 o'clock, each on a disc in the page's colour so the ring never crosses an icon.
    private func riders(side: CGFloat) -> some View {
        let radius = side / 2 - side * LookProgressRing.inset
        let angles = ScanHero.riderAngles(hero.riders.count)
        return ZStack {
            ForEach(Array(hero.riders.enumerated()), id: \.element.id) { index, rider in
                if LookBrowserIcons.image(at: rider.path) != nil {
                    let turn = 2 * Double.pi * angles[index]
                    LookBrowserIcon(path: rider.path, side: LookScanHeroLayout.rider)
                        .frame(width: LookScanHeroLayout.riderDisc, height: LookScanHeroLayout.riderDisc)
                        .lookSurface(.panel, in: Circle())
                        .opacity(settled ? 1 : 0).scaleEffect(settled ? 1 : Theme.Motion.pressScale)
                        .animation(Theme.Motion.base.delay(LookScanHeroLayout.riderDelay
                                                            + LookScanHeroLayout.stagger * Double(min(index, LookScanHeroLayout.staggerSteps))),
                                   value: entered)
                        .offset(x: radius * sin(turn), y: -radius * cos(turn))
                }
            }
        }
    }

    private func glow(_ tone: Theme.Look.HubTone) -> some View {
        let side = Theme.Look.HubTone.glowSide
        return RadialGradient(colors: tone.glow, center: .center, startRadius: 0, endRadius: side / 2)
            .frame(width: side, height: side)
            // Only at rest: Start Scan is gone while a scan runs, so a pointer left where it was lights nothing.
            .opacity(settled ? (lit && hero.stage == .rest ? 1 : Theme.Look.HubTone.glowRest) : 0)
            .animation(Theme.Motion.slow, value: entered)
            .animation(reduceMotion ? nil : Theme.Motion.quick, value: lit)
            .allowsHitTesting(false)
    }
}

/// Smart Clean's ring as ticks (SH2; mock `ticks`): `count` short radial strokes on the hub's track circle, clockwise from 12 o'clock.
struct LookHubTicks: Shape {
    let count: Int

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        var path = Path()
        for turn in ScanHero.riderAngles(count) {
            let ends = Self.ends(turn: turn, side: side)
            // 12 o'clock is up, and a view's y runs down.
            path.move(to: CGPoint(x: rect.midX + ends.inner.x, y: rect.midY - ends.inner.y))
            path.addLine(to: CGPoint(x: rect.midX + ends.outer.x, y: rect.midY - ends.outer.y))
        }
        return path
    }

    /// A tick's two ends from the ring's centre, `turn` of a turn clockwise from 12 o'clock, with y running up: centred on the track
    /// circle (`LookProgressRing.inset`), so the ticks sit where the track would.
    static func ends(turn: Double, side: CGFloat) -> (inner: CGPoint, outer: CGPoint) {
        let radius = side / 2 - side * LookProgressRing.inset
        let half = side * length / 2
        let angle = 2 * Double.pi * turn
        let direction = CGPoint(x: sin(angle), y: cos(angle))
        return (CGPoint(x: direction.x * (radius - half), y: direction.y * (radius - half)),
                CGPoint(x: direction.x * (radius + half), y: direction.y * (radius + half)))
    }

    /// The mock draws each tick 7 px long and 3 px wide on the 140 px ring; a lit one 3.6 px wide.
    static let length: CGFloat = 7.0 / 140, width: CGFloat = 3.0 / 140, litWidth: CGFloat = 3.6 / 140
}

/// A figure under the hub's title while a scan runs (mock `.figs`): the value over its label, as Smart Clean's three. Hidden with its
/// room kept until it has a value to show, so nothing moves when it appears. Hidden from VoiceOver: the hub's ring speaks the same
/// words as its value, once.
struct LookHubFigure: View {
    let figure: ScanHeroFigure

    var body: some View {
        VStack(spacing: 0) {
            Text(figure.value).font(.scaled(.subfigure, .title)).numerals().lineLimit(1)
            Text(figure.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        }
        .fixedSize()
        .opacity(figure.shown ? 1 : 0)
        .accessibilityHidden(true)
    }
}

/// A browser's own icon, from the copy macOS has installed at `path`. Draws nothing when that copy is gone.
struct LookBrowserIcon: View {
    let path: String
    let side: CGFloat

    var body: some View {
        if let image = LookBrowserIcons.image(at: path) {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: side, height: side)
        }
    }
}

/// The icons of the browsers on a hub, read once each: at most core's eight browsers, so nothing is ever dropped.
@MainActor enum LookBrowserIcons {
    private static var cache: [String: NSImage] = [:]
#if TINY_SNAPSHOTS
    /// A scene's stand-in for a browser this Mac has no copy of (`LookBrowsersSnapshot`); nil in the app.
    static var standIn: ((String) -> NSImage?)?
#endif

    static func image(at path: String) -> NSImage? {
        if let cached = cache[path] { return cached }
        // A bundle that is gone would read as Finder's blank document icon.
        guard FileManager.default.fileExists(atPath: path) else {
#if TINY_SNAPSHOTS
            return standIn?(path)
#else
            return nil
#endif
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache[path] = image
        return image
    }
}

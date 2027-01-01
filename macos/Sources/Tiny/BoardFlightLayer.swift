import SwiftUI

// A clean's flight over the board (spec 2026-12-13-widget-board, D277 to D279), and a result line's count (D279). What flies is
// `BoardFlight`'s; these draw it.
//
// Public API
//   \.boardFlight, \.boardGlow       the window's flight and the tiles it lights up
//   BoardTileAnchors                 where each tile stands, by its id
//   BoardFlightLayer(anchors:)       the dots; still at `\.boardFlightStill` in a scene
//   CountUpText(text:counts:)        a line whose size counts up when the line changes

private struct BoardFlightKey: EnvironmentKey { static let defaultValue: BoardFlight? = nil }
private struct BoardGlowKey: EnvironmentKey { static let defaultValue: BoardGlow? = nil }
private struct CountedLinesKey: EnvironmentKey { static let defaultValue: CountedLines? = nil }
private struct SheetIsAsideKey: EnvironmentKey { static let defaultValue = false }
private struct BoardFlightStillKey: EnvironmentKey { static let defaultValue: TimeInterval? = nil }

extension EnvironmentValues {
    var boardFlight: BoardFlight? {
        get { self[BoardFlightKey.self] }
        set { self[BoardFlightKey.self] = newValue }
    }

    var boardGlow: BoardGlow? {
        get { self[BoardGlowKey.self] }
        set { self[BoardGlowKey.self] = newValue }
    }

    /// The open sheet's result lines so far (`CountUpText`); nil outside a sheet, where nothing counts.
    var countedLines: CountedLines? {
        get { self[CountedLinesKey.self] }
        set { self[CountedLinesKey.self] = newValue }
    }

    /// The sheet is out of sight while a clean's dots fly: a line that comes in then counts once the sheet is back.
    var sheetIsAside: Bool {
        get { self[SheetIsAsideKey.self] }
        set { self[SheetIsAsideKey.self] = newValue }
    }

    /// A scene's moment of the flight, in seconds; nil plays it.
    var boardFlightStill: TimeInterval? {
        get { self[BoardFlightStillKey.self] }
        set { self[BoardFlightStillKey.self] = newValue }
    }
}

/// The bounds of every tile on the board, by its id.
struct BoardTileAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

/// The dots of a clean that just ended, drawn over the tiles for `BoardFlight.lasts` and gone after. It takes no click and says nothing: the
/// tiles' figures carry the meaning.
struct BoardFlightLayer: View {
    let anchors: [String: Anchor<CGRect>]
    #if TINY_SNAPSHOTS
    /// The streams the last still found both tiles for, so its scene fails when one is missing.
    @MainActor static var stillPaths = 0
    #endif
    @Environment(\.boardFlight) private var flight
    @Environment(\.boardFlightStill) private var still
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            // A scene's still is a picture, not a motion, and GitHub's Macs have Reduce Motion on: skipped for that, it drew nothing.
            if let flight, !reduceMotion || still != nil {
                if let still {
                    dots(flight, at: still, in: geometry)
                } else {
                    TimelineView(.animation) { clock in dots(flight, at: clock.date.timeIntervalSince(flight.startedAt), in: geometry) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func dots(_ flight: BoardFlight, at elapsed: TimeInterval, in geometry: GeometryProxy) -> some View {
        // A tile that is hidden or not on the board has no place: nothing flies from it or to it.
        let paths = flight.streams.compactMap { stream in
            anchors[stream.from].flatMap { from in anchors[stream.to].map { (stream: stream, from: geometry[from], to: geometry[$0]) } }
        }
        #if TINY_SNAPSHOTS
        if still != nil { Self.stillPaths = paths.count }
        #endif
        return Canvas { context, _ in
            for path in paths {
                let from = path.from.insetBy(dx: BoardLayout.gap, dy: BoardLayout.gap), to = path.to.insetBy(dx: BoardLayout.gap, dy: BoardLayout.gap)
                for dot in BoardFlight.dots(of: path.stream, at: elapsed) {
                    let start = CGPoint(x: from.minX + from.width * dot.from.x, y: from.minY + from.height * dot.from.y)
                    let end = CGPoint(x: to.minX + to.width * dot.to.x, y: to.minY + to.height * dot.to.y)
                    let bend = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - dot.lift)
                    let along = dot.along, left = 1 - along
                    let x = left * left * start.x + 2 * along * left * bend.x + along * along * end.x
                    let y = left * left * start.y + 2 * along * left * bend.y + along * along * end.y
                    context.fill(Path(ellipseIn: CGRect(x: x - dot.radius, y: y - dot.radius, width: 2 * dot.radius, height: 2 * dot.radius)),
                                 with: .color(Self.ink(path.stream.kind, dot.shade).opacity(dot.opacity)))
                }
            }
        }
    }

    private static func ink(_ kind: BoardFlight.Kind, _ shade: Double) -> Color {
        let blues = Theme.Look.Board.flightFreed
        return kind == .moved ? Theme.Look.Board.flightMoved : shade < 0.25 ? blues[0] : shade < 0.75 ? blues[1] : blues[2]
    }
}

/// The result lines one open sheet has shown. A line it opened with, or drew again after its tab changed, is no news.
@MainActor final class CountedLines {
    private let openedAt = Date()
    private var seen: Set<String> = []

    /// Whether `text` comes in for the first time, on a sheet that has stood for a moment.
    func isNew(_ text: String) -> Bool { seen.insert(text).inserted && Date().timeIntervalSince(openedAt) > 1 }
}

/// A result line's words. When the line comes in or changes while its sheet is open and `counts` holds, its size counts up from zero within `slow`; the
/// room is the whole line's from the first frame, and VoiceOver hears the whole line.
struct CountUpText: View {
    let text: String
    let counts: Bool
    @State private var startedAt: Date?
    @State private var waits = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @Environment(\.countedLines) private var lines
    @Environment(\.sheetIsAside) private var isAside

    private static let lasts = 0.6

    var body: some View {
        Text(text)
            .opacity(startedAt == nil ? 1 : 0)
            .accessibilityHidden(startedAt != nil)
            .overlay(alignment: .topLeading) {
                if let startedAt {
                    TimelineView(.animation) { clock in
                        let share = min(max(clock.date.timeIntervalSince(startedAt) / Self.lasts, 0), 1)
                        Text(CountUp.text(text, share: 1 - pow(1 - share, 3)))
                    }
                    // The final words, not the digits on their way.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(text)
                }
            }
            .onAppear { count() }
            .onChange(of: text) { count() }
            .onChange(of: isAside) { if !isAside, waits { start() } }
            .task(id: startedAt) {
                guard startedAt != nil else { return }
                try? await Task.sleep(for: .seconds(Self.lasts))
                if !Task.isCancelled { startedAt = nil }
            }
    }

    private func count() {
        guard lines?.isNew(text) == true else {
            startedAt = nil
            waits = false
            return
        }
        if isAside { waits = true } else { start() }
    }

    private func start() {
        waits = false
        startedAt = counts && playsEntryMotion && !reduceMotion ? .now : nil
    }
}

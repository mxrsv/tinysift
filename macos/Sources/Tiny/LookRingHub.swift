import SwiftUI

// Look v2's ring hub (LV-S4, LV-L8, LV-C3, LV-C4; section 5 "the scan ring's colour"), Look v2 mock
// `ringSvg` and `.hero0.sm2.ring` (Smart Clean's four
// states), `.lgring` (Large Files' summary strip, `LookSummaryStrip`), and
// the turning arc (Large Files' hub). A 140 pt ring with the page's mark inside: empty on Idle, filling in neutral ink while scanning,
// in the action blue while cleaning, full in the state green with a check when done. Work that measures nothing (Large Files' scan:
// core reports a count, never a share) turns a short arc instead of filling one, and a state that ended badly draws the mark in its
// state colour inside the empty ring. The mark is a slot: the caller passes the page's glyph or an SF Symbol.
//
// Public API
//   LookRingHub(phase:spoken:value:hero:lit:mark:)  the hub: the ring, the mark (or Done's check) inside, one VoiceOver element;
//                                          `value`, when given, replaces the phase's own words as VoiceOver's value (default nil);
//                                          `hero`, when given, draws the page's own hero in place of the ring (`LookScanHeroRing`,
//                                          ), and `lit` brightens its glow
//   LookRingHub(phase:spoken:value:hero:lit:symbol:) the same with an SF Symbol as the mark
//   LookRingHub.Phase                      idle, scanning(share), cleaning(share), done(freed:), counting, flagged(LookRingFlag)
//   LookRingHub.Phase.value(_:)            VoiceOver's value: the caller's words, else the phase's own (`spoken`)
//   LookRingFlag                           warning, critical: the state colour a flagged ring's mark takes, and its own words
//   LookRingMark(share:tone:side:mark:)    the ring with a glyph at its centre, any size (the summary strip's is 56)
//   LookProgressRing(share:tone:track:)    the ring alone: the track circle (in `track`, the neutral track by default), then an arc
//                                          from 12 o'clock
//   LookTurningArc(tone:)                  (LookTurningArc.swift) the arc that turns over a `LookProgressRing`, absent with motion off

struct LookRingHub<Mark: View>: View {
    enum Phase: Equatable {
        /// Before the first scan: the track only.
        case idle
        /// A scan, `share` (0 to 1) of its places checked: neutral ink, never blue (nothing is taken).
        case scanning(Double)
        /// A clean, `share` of what it takes processed: the action blue, what a Clean takes (LV-C3).
        case cleaning(Double)
        /// Finished: full in the state green with a check when something was freed (LV-C4); full in `idle` with a quiet check when
        /// nothing was (the mock's `nothing`).
        case done(freed: Bool)
        /// Work that measures nothing (LV-L8): the track and a short neutral arc that turns while motion plays, and no arc at all when
        /// it does not, since a still arc would read as a gauge a fifth full. Never spoken as a percentage.
        case counting
        /// Ended in a state the mark carries (LV-L8): the track only, the caller's mark in the flag's state colour (LV-C4), no check.
        case flagged(LookRingFlag)

        /// How much of the ring is drawn, 0 to 1; a share that is not a number draws none. `counting`'s turning arc is not a share.
        var share: Double {
            switch self {
            case .idle, .counting, .flagged: 0
            case .scanning(let share), .cleaning(let share): share.isFinite ? min(max(share, 0), 1) : 0
            case .done: 1
            }
        }

        /// The arc's tone, `counting`'s turning arc included; a flagged ring draws no arc, so its tone is the flag's.
        var tone: Color {
            switch self {
            case .idle, .scanning, .counting: Theme.Look.ink2
            case .cleaning: Theme.Look.action
            case .done(let freed): freed ? Theme.Look.ok : Theme.Look.idle
            case .flagged(let flag): flag.tone
            }
        }

        /// Done draws a check in place of the mark (unboxed, LV-S4); no other phase does.
        var showsCheck: Bool { if case .done = self { true } else { false } }

        /// Whether the ring carries the arc that turns (`LookTurningArc`); it draws only while motion plays.
        var turns: Bool { self == .counting }

        /// The mark's colour: `ink`, the check `ok`, `ink3` when nothing was freed, the flag's state colour when flagged.
        var markTone: Color {
            switch self {
            case .done(let freed): freed ? Theme.Look.ok : Theme.Look.ink3
            case .flagged(let flag): flag.tone
            default: Theme.Look.ink
            }
        }

        /// What VoiceOver adds after the hub's name when the caller gives no words of its own.
        var spoken: String {
            switch self {
            case .idle: "Not scanned"
            case .scanning: "Scanning, \(ResourceFormat.percent(share * 100))"
            case .cleaning: "Cleaning, \(ResourceFormat.percent(share * 100))"
            case .done(let freed): freed ? "Done" : "Done, nothing freed"
            case .counting: "Scanning"
            case .flagged(let flag): flag.spoken
            }
        }

        /// VoiceOver's value: the caller's words ("18,420 checked"), else the phase's own. Empty words count as none, so the hub never
        /// speaks an empty value.
        func value(_ words: String?) -> String {
            guard let words, !words.isEmpty else { return spoken }
            return words
        }
    }

    let phase: Phase
    /// The hub's name for VoiceOver: "Smart Clean".
    let spoken: String
    /// VoiceOver's value in the caller's words, in place of the phase's own (`Phase.value(_:)`); nil keeps the phase's.
    var value: String? = nil
    /// The page's own hero before and during a scan (`ScanHero`), in place of the ring below; nil draws the ring. What VoiceOver
    /// hears is the phase's either way.
    var hero: ScanHero? = nil
    /// Start Scan is under the pointer: the hero's glow brightens.
    var lit = false
    @ViewBuilder let mark: Mark

    var body: some View {
        Group {
            if let hero {
                LookScanHeroRing(hero: hero, lit: lit) { mark.font(.fitted(Self.side * Self.markShare, .title)) }
            } else {
                LookRingMark(share: phase.share, tone: phase.tone, side: Self.side, markShare: Self.markShare) {
                    if phase.showsCheck { Image(systemName: Self.check) } else { mark }
                }
                .overlay { if phase.turns { LookTurningArc(tone: phase.tone) } }
                .foregroundStyle(phase.markTone)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityValue(phase.value(value))
    }

    /// The hub's ring (LV-S4).
    static var side: CGFloat { 140 }
    /// The mark is a quarter of the ring (the mock's 32 px glyph in 140).
    static var markShare: CGFloat { 0.25 }
    static var check: String { "checkmark" }
}

extension LookRingHub where Mark == LookRingSymbol {
    /// A hub whose mark is an SF Symbol.
    init(phase: Phase, spoken: String, value: String? = nil, hero: ScanHero? = nil, lit: Bool = false, symbol: String) {
        self.init(phase: phase, spoken: spoken, value: value, hero: hero, lit: lit) { LookRingSymbol(name: symbol) }
    }
}

/// The state colour a flagged ring's mark takes (LV-C4), and what VoiceOver says for it with no words from the caller. Only the two a
/// state that ended badly needs: a partial result (warning) and a failure (critical).
enum LookRingFlag: Equatable {
    case warning
    case critical

    var tone: Color {
        switch self {
        case .warning: Theme.Look.warning
        case .critical: Theme.Look.critical
        }
    }

    var spoken: String {
        switch self {
        case .warning: "Needs attention"
        case .critical: "Failed"
        }
    }
}

/// An SF Symbol as a ring's mark; its size and weight come from `LookRingMark`.
struct LookRingSymbol: View {
    let name: String

    var body: some View { Image(systemName: name) }
}

/// A ring `side` wide with a glyph at its centre sized to the ring: `markShare` of its side, in the title weight (LV-I1: a mark beside a
/// key figure). Hidden from VoiceOver: the block that holds it speaks.
struct LookRingMark<Mark: View>: View {
    let share: Double
    let tone: Color
    let side: CGFloat
    let markShare: CGFloat
    @ViewBuilder let mark: Mark

    var body: some View {
        ZStack {
            LookProgressRing(share: share, tone: tone)
            mark.font(.fitted(side * markShare, .title))
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The ring alone (mock `ringSvg`): the track circle, then an arc of `share` from 12 o'clock in `tone`, its stroke a thirtieth of the side.
/// It fills over `base` as the share moves; Reduce Motion sets it at once.
struct LookProgressRing: View {
    let share: Double
    let tone: Color
    /// The track's colour: neutral, or a hub's identity tone mixed into it before a scan (`Theme.Look.HubTone.track`).
    var track = Theme.Look.track
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let width = side * Self.thickness
            ZStack {
                Circle().inset(by: side * Self.inset).stroke(track, lineWidth: width)
                if share > 0 {
                    Circle().inset(by: side * Self.inset).trim(from: 0, to: share)
                        .stroke(tone, style: StrokeStyle(lineWidth: width, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .frame(width: side, height: side)
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: share)
    }

    /// The mock draws a 4 px stroke on a circle of radius 54 in a 120 px view box: the stroke's middle 6 px inside the edge.
    static let thickness: CGFloat = 4.0 / 120, inset: CGFloat = 6.0 / 120
}

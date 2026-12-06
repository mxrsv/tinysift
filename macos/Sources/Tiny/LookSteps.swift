import SwiftUI

// Look v2's stepped bar, as logic (LV-C2, LV-C3, LV-C5, LV-S3;
// item 12). Mock: `barSegments` and `BAR_TONES` (Smart
// Clean's hero bar), `PART` (a category's parts), `FOLDER_HUES` (Storage Explorer). `LookSteppedBar` draws it; a region's rows read their
// dot's tone from the same value (`tone(of:)`), so the bar and the rows cannot disagree (A5). A logic type: no view.
//
// Public API
//   LookSteps(parts:tones:rest:more:)   a whole cut into parts, largest first, each with its tone; the rest (unselected, Free) as track
//   LookSteps.Tones                     `.ramp(_)`, `.action`, `.folders`: one tone in steps, or Storage Explorer's hue per folder
//   segments, rest, shown, tone(of:)    the tinted parts; the remainder; both, in bar order; the tone a named part's row carries

struct LookSteps: Equatable {
    /// How the parts take their colour.
    enum Tones: Equatable {
        /// One tone in steps (LV-C2, LV-C3): largest part first, one step each; past the last step the smallest parts join one
        /// `N more` part in the last step, so every visible part has its own step.
        case steps([Color])
        /// One hue per part, the largest first (LV-C5, Storage Explorer only); a part past the last hue is `idle`, on its own.
        case hues([Color])

        /// A data category's parts (LV-C8, mock `PART`): its main tone, the lightest, the darkest, then step 4.
        static func ramp(_ ramp: Theme.Look.Ramp) -> Tones { .steps(Theme.Look.Ramp.partSteps.map { ramp($0) }) }
        /// What a Clean takes (LV-S3, mock `BAR_TONES`): the four steps of the action blue.
        static var action: Tones { .steps(Theme.Look.actionSteps) }
        /// Storage Explorer's folders (spec section 5, mock `FOLDER_HUES`): the main tone of each of the four category ramps.
        static var folders: Tones {
            let ramps: [Theme.Look.Ramp] = [.cpu, .memory, .network, .storage]
            return .hues(ramps.map { $0(.main) })
        }
    }

    /// One part of the whole as its owner reads it: a category, a folder, a kind of memory.
    struct Part: Equatable {
        let name: String
        /// The part's amount in the whole's unit (bytes, percent); a part with none, or a value that is not a number, is not drawn.
        let value: Double
    }

    /// A part as the bar draws it.
    struct Segment: Equatable, Identifiable {
        /// The part's name, or `N more` for the parts grouped in the last step.
        let name: String
        let value: Double
        /// 0 to 1 of the whole, the rest included.
        let share: Double
        let tone: Color
        /// The parts it stands for: one, or every part of `N more`.
        let members: [String]
        /// The remainder (unselected, Free, Other): the bar's track, never a step.
        let isRest: Bool
        var id: String { name }
    }

    /// The least share of the whole a part is drawn with on its own: under it the part joins `N more` (owner, 2026-11-22: slivers of
    /// white at the end of the bar). A mock bar part is at least 3 px (`.pbar i`, index.html:319), about 0.3% of a 1000 pt bar.
    static let minimumShare = 0.01

    /// The tinted parts, largest first.
    let segments: [Segment]
    /// The remainder, drawn last as the track; nil when there is none.
    let rest: Segment?

    /// `parts` in any order; `rest` the remainder of the whole (Smart Clean's unselected categories, a disk's free space), drawn in
    /// `restTone`; `more` names the grouped parts (`3 more`, `3 more categories`). `keepsOrder` lays the parts as given and gives each
    /// the step of its place in `parts`, a part with nothing included: a breakdown's Apps, Agents and macOS keep their steps while one of
    /// them reads 0 or the sizes trade places (mock `PART`, CPU and Memory); a category with more parts than steps is not for it.
    init(parts: [Part], tones: Tones, rest: Part? = nil, restTone: Color = Theme.Look.track, keepsOrder: Bool = false,
         more: (Int) -> String = { "\($0) more" }) {
        let slotted = parts.enumerated().filter { $0.element.value.isFinite && $0.element.value > 0 }
        // Largest first; a tie keeps the caller's order, so equal parts never trade tones between two draws.
        let ranked = keepsOrder ? slotted.map(\.element) : slotted.sorted {
            $0.element.value != $1.element.value ? $0.element.value > $1.element.value : $0.offset < $1.offset
        }.map(\.element)
        let restValue = rest.map { $0.value.isFinite ? max($0.value, 0) : 0 } ?? 0
        let whole = ranked.reduce(0) { $0 + $1.value } + restValue
        let share = { (value: Double) in whole > 0 ? value / whole : 0 }
        var drawn: [Segment] = []
        switch tones {
        case .steps(let steps) where !steps.isEmpty && keepsOrder:
            drawn = slotted.map { slot, part in
                Segment(name: part.name, value: part.value, share: share(part.value), tone: steps[slot % steps.count], members: [part.name], isRest: false)
            }
        case .steps(let steps) where !steps.isEmpty:
            var head = ranked.count > steps.count ? Array(ranked.prefix(steps.count - 1)) : ranked
            // A part under `minimumShare` of the whole is never a sliver of its own (owner, 2026-11-22): it joins the `N more` part, and
            // when that is as thin it joins the part before it.
            while head.count > 1, let last = head.last, share(last.value) < Self.minimumShare { head.removeLast() }
            let tail = Array(ranked.dropFirst(head.count))
            let tailValue = tail.reduce(0) { $0 + $1.value }
            let foldsIntoLast = !tail.isEmpty && !head.isEmpty && share(tailValue) < Self.minimumShare
            drawn = head.enumerated().map { index, part in
                guard foldsIntoLast, index == head.count - 1 else {
                    return Segment(name: part.name, value: part.value, share: share(part.value), tone: steps[index], members: [part.name], isRest: false)
                }
                let value = part.value + tailValue
                return Segment(name: part.name + " + " + more(tail.count), value: value, share: share(value), tone: steps[index],
                               members: [part.name] + tail.map(\.name), isRest: false)
            }
            if !tail.isEmpty, !foldsIntoLast, let last = steps.last {
                drawn.append(Segment(name: more(tail.count), value: tailValue, share: share(tailValue), tone: last, members: tail.map(\.name), isRest: false))
            }
        case .steps:
            drawn = []
        case .hues(let hues):
            drawn = ranked.enumerated().map { index, part in
                Segment(name: part.name, value: part.value, share: share(part.value), tone: index < hues.count ? hues[index] : Theme.Look.idle,
                        members: [part.name], isRest: false)
            }
        }
        segments = drawn
        self.rest = rest.flatMap { part in
            restValue > 0 ? Segment(name: part.name, value: restValue, share: share(restValue), tone: restTone, members: [part.name], isRest: true) : nil
        }
    }

    /// The parts and then the remainder, in the order the bar lays them.
    var shown: [Segment] { segments + (rest.map { [$0] } ?? []) }

    /// The tone the row of part `name` carries (its dot, its bar): its segment's, also when it sits in `N more`; nil for a part the
    /// bar does not tint (an unselected row, which stays neutral, LV-S3).
    func tone(of name: String) -> Color? { segments.first { $0.members.contains(name) }?.tone }

    /// The whole, the rest included.
    var whole: Double { shown.reduce(0) { $0 + $1.value } }

    /// Nothing to draw: the bar shows its empty track.
    var isEmpty: Bool { shown.isEmpty }
}

extension LookSteps.Tones {
    /// A hero strip's parts in the disk-space blue, largest first.
    static var diskSpace: LookSteps.Tones { .steps(Theme.Look.diskSpaceSteps) }
}

import SwiftUI

// How a marked figure is drawn where a model hands over the figure and its mark (SM1, SM2, SM7). `CleanSizeMark` writes the notation; this
// draws its parts: the words of a ceiling before the figure in the quiet ink at a small step, the `+` of a floor after it.
//
// Public API
//   MarkedFigureText(_:mark:quiet:hangs:)   a figure without its mark and the mark, drawn in the font its caller sets
//   View.hangingTrail(_:color:font:)        a trailing mark that hangs past the view's trailing edge and takes no room

/// A figure with its mark drawn apart. The figure keeps the caller's font; the lead words are one step smaller. With `hangs`, the `+`
/// sits outside the figure's trailing edge and takes no room, so a marked and an exact figure in one right-aligned column line up on
/// their digits (SM7); without it the `+` follows the figure. VoiceOver says the mark's words, never "plus".
struct MarkedFigureText: View {
    let figure: String
    let mark: CleanSizeMark
    let quiet: Color
    var hangs = true

    init(_ figure: String, mark: CleanSizeMark, quiet: Color, hangs: Bool = true) {
        (self.figure, self.mark, self.quiet, self.hangs) = (figure, mark, quiet, hangs)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            if !mark.lead.isEmpty { Text(mark.lead).font(.scaled(.caption)).foregroundStyle(quiet) }
            if hangs {
                Text(figure).hangingTrail(mark, color: quiet)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(figure)
                    if !mark.trail.isEmpty { Text(mark.trail).foregroundStyle(quiet) }
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel([mark.spokenLead, figure].filter { !$0.isEmpty }.joined(separator: " "))
    }
}

extension TypeScale.Step {
    /// The step one larger than `self`: a floor's `+` after a big figure is drawn one step above the unit it follows, in the quiet ink,
    /// as the approved mock draws it on the hero and the buy sheet.
    var plus: TypeScale.Step {
        let all = TypeScale.Step.allCases
        return all[min(all.count - 1, (all.firstIndex(of: self) ?? 0) + 1)]
    }
}

extension View {
    /// The mark's `trail` hangs past this view's trailing edge without taking room, in `color` and the surrounding font unless `font` says
    /// otherwise. Nothing is drawn for a mark with no trail.
    func hangingTrail(_ mark: CleanSizeMark, color: Color, font: Font? = nil) -> some View {
        // Hung on the view, not laid out beside it: the `+` starts at the view's trailing edge, on its baseline, and overflows to the
        // right, so the view's own width, and the digits, stay put. No `if` around it: the overlay does not see an alignment guide set
        // under a conditional, and the `+` then lands on the figure's last letter. An empty trail draws nothing.
        let trail = Text(mark.trail).foregroundStyle(color)
        return overlay(alignment: Alignment(horizontal: .trailing, vertical: .firstTextBaseline)) {
            (font.map { trail.font($0) } ?? trail).fixedSize().alignmentGuide(.trailing) { $0[.leading] }
        }
    }
}

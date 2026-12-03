import Foundation

/// The two sizes of the verdict: CPU carries a right column; RAM's chip and swap line sit in its figure column; Agents' lean page has neither. Both set the total at `display`, its unit and
/// the sentence at `title` (until 2026-11-15 the lean page drew 56 and 22 pt against 52 and 21).
struct VerdictStyle: Equatable, Sendable {
    /// The tile's floor: it grows when its figure needs more, so the second line never touches the edge. The two presets share the vertical padding.
    let height: CGFloat
    let verticalPadding: CGFloat
    let horizontalPadding: CGFloat
    let gap: CGFloat
    let secondGap: CGFloat
    let sentenceWidth: CGFloat
    /// `nil` lets the figure take its own width.
    let figureWidth: CGFloat?

    static let standard = VerdictStyle(height: 112, verticalPadding: 14, horizontalPadding: 18, gap: 30,
                                       secondGap: 8, sentenceWidth: 560, figureWidth: 250)
    static let lean = VerdictStyle(height: 98, verticalPadding: 14, horizontalPadding: 24, gap: 40,
                                   secondGap: 10, sentenceWidth: 600, figureWidth: nil)

    static let total = TypeScale.Step.display
    static let sentence = TypeScale.Step.title

    /// CPU's right column width in the mock.
    static let sideWidth: CGFloat = 170
    /// The room the sentence column keeps in one row: two lines of the longest sentence, and the pips row beside it.
    static let middleMinimum: CGFloat = 440
    /// A figure that sizes itself is budgeted as the standard one.
    private static let figureBudget: CGFloat = 250
    /// A figure with RAM's chip and swap line, budgeted at its worst: `Critical` with its symbol beside `17,88 of 24 GB`, and
    /// `Swap 12,3 GB ↓ 12,3 GB in 24 min` after the headroom line (the mock measured 325 pt for the usual `Normal` case).
    private static let figureWithNoteBudget: CGFloat = 400
    /// What the stacked tile adds to `height`: the sentence row under the figure row.
    static let stackedExtra: CGFloat = 100

    /// Narrower than this the tile stacks: the figure and the side keep the first row, the sentence and the glyphs take the second, so
    /// nothing is squeezed or cut and the tile grows by `stackedExtra`.
    func stacks(_ content: VerdictContent, in width: CGFloat) -> Bool {
        let side = content.side == .none ? 0 : gap + Self.sideWidth
        let figure = content.widensFigure ? Self.figureWithNoteBudget : (figureWidth ?? Self.figureBudget)
        return width < 2 * horizontalPadding + figure + gap + Self.middleMinimum + side
    }
}

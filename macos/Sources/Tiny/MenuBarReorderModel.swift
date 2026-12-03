import CoreGraphics
import Foundation

/// The arithmetic of a list that reorders under a drag (PP2, SE-40): where the dragged
/// row would land, how far each other row slides to open its slot, and how a reorder of the rows shown folds back into the full
/// order the store keeps. Pure values: the view measures the rows and draws, this decides.
///
/// Rows stack top to bottom with `gap` between them; row `i` has height `heights[i]`. `from` is the dragged row's index in the order
/// as it stands, `translation` how far the pointer has pulled it down (up is negative) from where it rests.
enum MenuBarReorder {
    /// Where row `index` rests, from the list's top.
    static func origin(of index: Int, heights: [CGFloat], gap: CGFloat) -> CGFloat {
        heights.prefix(index).reduce(0) { $0 + $1 + gap }
    }

    /// The pull that keeps the dragged row inside the list: it never leaves above the first slot or below the last.
    static func clamped(_ translation: CGFloat, from: Int, heights: [CGFloat], gap: CGFloat) -> CGFloat {
        guard heights.indices.contains(from) else { return 0 }
        let top = -origin(of: from, heights: heights, gap: gap)
        let bottom = origin(of: heights.count - 1, heights: heights, gap: gap) + heights[heights.count - 1] - heights[from]
            - origin(of: from, heights: heights, gap: gap)
        return min(max(translation, top), max(top, bottom))
    }

    /// The index the dragged row takes if dropped now: the number of other rows whose middle sits above the dragged row's middle.
    static func target(from: Int, translation: CGFloat, heights: [CGFloat], gap: CGFloat) -> Int {
        guard heights.indices.contains(from) else { return from }
        let middle = origin(of: from, heights: heights, gap: gap) + heights[from] / 2 + translation
        return heights.indices.filter { $0 != from }.filter { index in
            origin(of: index, heights: heights, gap: gap) + heights[index] / 2 < middle
        }.count
    }

    /// How far row `index` slides while row `from` is held over slot `to`: the rows the dragged one passes move one row's height and
    /// gap toward the place it leaves; the dragged row itself follows the pointer, so it has no slide.
    static func slide(of index: Int, from: Int, to: Int, heights: [CGFloat], gap: CGFloat) -> CGFloat {
        guard index != from, heights.indices.contains(from) else { return 0 }
        let step = heights[from] + gap
        if from < index && index <= to { return -step }
        if to <= index && index < from { return step }
        return 0
    }

    /// `items` with the one at `from` taken out and put at `to`.
    static func moving<Item>(_ items: [Item], from: Int, to: Int) -> [Item] {
        guard items.indices.contains(from), from != to else { return items }
        var next = items
        let item = next.remove(at: from)
        next.insert(item, at: min(max(to, 0), next.count))
        return next
    }

    /// What is left of the pull once the order is applied: the dragged row's pointer position less where its new slot rests, so
    /// putting the order in place and then easing this to zero settles the row into the gap without a jump.
    static func settling(translation: CGFloat, from: Int, to: Int, heights: [CGFloat], gap: CGFloat) -> CGFloat {
        let placed = moving(heights, from: from, to: to)
        return origin(of: from, heights: heights, gap: gap) + translation - origin(of: to, heights: placed, gap: gap)
    }

    /// The full order with the rows shown replaced by `shown` in their new order, each in the next place a shown row holds; items the
    /// page does not show (Battery on a Mac without one) keep their places.
    static func merging<Item: Hashable>(_ shown: [Item], into full: [Item]) -> [Item] {
        let present = Set(shown)
        var queue = shown[...]
        return full.map { item in
            guard present.contains(item), let next = queue.popFirst() else { return item }
            return next
        }
    }
}

import CoreGraphics

/// Where an arrow key takes keyboard focus on the board (spec 2026-12-13-widget-board, D129): left and right along the tiles on the
/// focused tile's line, STORAGE into APPS included, up and down to the nearest line and on it the tile nearest sideways. A logic type:
/// it reads the frames the tiles report, so a wrapped row and a rearranged board move as they are drawn.
enum BoardFocusMove {
    enum Direction: CaseIterable, Sendable { case left, right, up, down }

    /// The tile `direction` of `current`; with no tile focused, the board's first; nil where there is nowhere to go.
    static func target(from current: String?, _ direction: Direction, frames: [String: CGRect]) -> String? {
        guard let current, let from = frames[current] else { return first(frames) }
        let others = frames.filter { $0.key != current }
        switch direction {
        case .left, .right:
            let line = others.filter { sameLine($0.value, from) && (direction == .left ? $0.value.midX < from.midX : $0.value.midX > from.midX) }
            return line.min { (abs($0.value.midX - from.midX), $0.key) < (abs($1.value.midX - from.midX), $1.key) }?.key
        case .up, .down:
            let beyond = others.filter { !sameLine($0.value, from) && (direction == .up ? $0.value.midY < from.midY : $0.value.midY > from.midY) }
            guard let nearest = beyond.min(by: { abs($0.value.midY - from.midY) < abs($1.value.midY - from.midY) })?.value else { return nil }
            let line = beyond.filter { sameLine($0.value, nearest) }
            return line.min { (abs($0.value.midX - from.midX), $0.value.minX) < (abs($1.value.midX - from.midX), $1.value.minX) }?.key
        }
    }

    /// Tiles are one height, so two on the same line overlap by more than half of it.
    private static func sameLine(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.midY - b.midY) < min(a.height, b.height) / 2
    }

    private static func first(_ frames: [String: CGRect]) -> String? {
        guard let top = frames.values.map(\.midY).min() else { return nil }
        return frames.filter { abs($0.value.midY - top) < $0.value.height / 2 }.min { $0.value.minX < $1.value.minX }?.key
    }
}

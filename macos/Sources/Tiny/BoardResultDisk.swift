import Foundation

// The startup disk after a run, for the Result sheet's bar (spec 2026-12-13-widget-board, D297). Logic only: `BoardResultPayoff` draws it.
//
// Public API
//   BoardResultDisk(space:freed:)   the bar's three parts and the two sentences under it; nil without the disk's size
//   widths(in:)                     each part's width, the freed one never too thin to see

struct BoardResultDisk: Equatable {
    let used: Int64
    /// What the run freed, as far as the free space really grew: macOS may still hold what was deleted, and other apps write meanwhile.
    let freed: Int64
    /// Free before the run, and whatever else grew the free space since.
    let free: Int64
    /// `55.1 GB free now`.
    let nowLine: String
    /// `was 46.4 GB`; nil when it reads as the same size.
    let wasLine: String?

    init?(space: LookSmartCleanFreeSpace?, freed bytes: UInt64) {
        guard let space, let capacity = space.capacity else { return nil }
        let grown = min(Int64(clamping: bytes), space.rise)
        used = capacity - space.now
        freed = grown
        free = space.now - grown
        let now = CleanCopy.bytes(UInt64(space.now)), was = CleanCopy.bytes(UInt64(space.before))
        nowLine = "\(now) free now"
        wasLine = now == was ? nil : "was \(was)"
    }

    /// The freed part's least width: a few GB of a large disk would be under a point.
    static let leastFreed: CGFloat = 4

    /// The parts over `width`, with `gap` between neighbours. A part of zero has no width and no gap.
    func widths(in width: CGFloat, gap: CGFloat) -> (used: CGFloat, freed: CGFloat, free: CGFloat) {
        let total = CGFloat(used + freed + free)
        let shown = [used, freed, free].filter { $0 > 0 }.count
        let room = width - gap * CGFloat(max(shown - 1, 0))
        guard total > 0, room > 0 else { return (0, 0, 0) }
        let green = freed > 0 ? min(max(room * CGFloat(freed) / total, Self.leastFreed), room) : 0
        let rest = CGFloat(used + free)
        guard rest > 0 else { return (0, green, 0) }
        let left = room - green
        return (left * CGFloat(used) / rest, green, left * CGFloat(free) / rest)
    }
}

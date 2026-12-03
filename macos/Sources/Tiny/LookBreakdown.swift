import Foundation

/// A Breakdown card's parts (NL-F21, NL-F26, NL-F48): the category split of one list read (`StatsSplit`, which scales the parts to
/// the whole and never lets one go negative), then what is free or idle. The parts add up to the whole the card names. A logic type.
struct LookBreakdown: Equatable {
    struct Part: Equatable, Identifiable {
        let name: String
        /// In the card's unit: percent of the Mac for CPU, GiB for Memory.
        let value: Double
        /// `value` over `whole`, 0 to 1.
        let share: Double
        /// The free or idle part, drawn grey (DS67).
        let isRest: Bool
        /// The share as the card writes it, a whole percent; the parts' percents add up to exactly 100 (largest remainder), so the card
        /// never reads 101 or 99.
        var percent = 0
        var id: String { name }
    }

    let parts: [Part]
    /// What the parts add up to: 100 (percent of the Mac) or the Mac's RAM in GiB.
    let whole: Double

    /// The part's hue slot among `Theme.Look.parts`, in list order; nil for the rest part.
    func slot(of part: Part) -> Int? {
        guard !part.isRest else { return nil }
        return parts.filter { !$0.isRest }.firstIndex(of: part)
    }

    /// The parts a card always lists, in this order, even at 0: a list that gains or loses a row as a reading crosses a threshold
    /// makes the card jump. Tools, Compressed and Other read inside macOS, the part that already holds what no row accounts for.
    static let fixed: [StatsCategory] = [.apps, .agents, .macOS]

    private init(split: StatsSplit, whole: Double, rest: String) {
        let shares = Self.fixed.map { category in
            let value = split.shares
                .filter { $0.category == category || (category == .macOS && !Self.fixed.contains($0.category)) }
                .reduce(0) { $0 + $1.value }
            return StatsSplit.Share(category: category, value: value)
        }
        self.parts = Self.parts(shares, whole: whole, rest: rest)
        self.whole = whole
    }

    /// `shares` and the rest part (what is left of `whole`), each with its written percent.
    private static func parts(_ shares: [StatsSplit.Share], whole: Double, rest: String) -> [Part] {
        let used = shares.reduce(0) { $0 + $1.value }
        let left = max(0, whole - used)
        let parts = shares.map { Part(name: $0.category.title, value: $0.value, share: $0.value / whole, isRest: false) }
            + [Part(name: rest, value: left, share: left / whole, isRest: true)]
        return zip(parts, wholePercents(parts.map(\.share))).map { part, percent in
            var part = part
            part.percent = percent
            return part
        }
    }

    /// Shares (adding up to 1) as whole percents adding up to exactly 100: each rounded down, then the points left go to the largest
    /// remainders, earlier parts first on a tie.
    static func wholePercents(_ shares: [Double]) -> [Int] {
        let scaled = shares.map { max(0, $0) * 100 }
        var percents = scaled.map { Int($0.rounded(.down)) }
        let total = Int(scaled.reduce(0, +).rounded())
        let order = scaled.indices.sorted { (scaled[$0] - Double(percents[$0]), $1) > (scaled[$1] - Double(percents[$1]), $0) }
        for index in order.prefix(max(0, total - percents.reduce(0, +))) { percents[index] += 1 }
        return percents
    }

    /// CPU (NL-F26, `[I 36]`): `split` is `CPUSuspectsModel.categories`, each category a percent of the whole Mac, macOS holding what
    /// no row accounts for (DS33); Idle is 100 minus the split's total, never below zero.
    static func cpu(_ split: StatsSplit?) -> LookBreakdown? {
        guard let split else { return nil }
        return LookBreakdown(split: split, whole: 100, rest: "Idle")
    }

    /// Memory (NL-F21, `[I 31]`): `split` is `RAMComposition.split`, in GiB, adding up to what is used; Free is the RAM's total minus
    /// that, never below zero.
    static func memory(_ split: StatsSplit?, totalGiB: Double) -> LookBreakdown? {
        guard let split, totalGiB.isFinite, totalGiB > 0 else { return nil }
        return LookBreakdown(split: split, whole: max(totalGiB, split.total), rest: "Free")
    }
}

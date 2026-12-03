import Foundation

/// The categories a stats page splits a measure into (CP9, SP98): Apps, Agents, macOS, Tools, Other, and on RAM Compressed. Every tile
/// belongs to one, from what grouping already knows (`AppGroupKind`); the figures of a split add up to the verdict's. CPU uses it now,
/// RAM's `Where it went` later (SP99). A model, no view: the checks read it.
enum StatsCategory: String, CaseIterable, Hashable, Sendable {
    /// The legend's order, as the mock lists them.
    case apps, agents, macOS, tools, compressed, other

    var title: String {
        switch self {
        case .apps: "Apps"
        case .agents: "Agents"
        case .macOS: "macOS"
        case .tools: "Tools"
        case .compressed: "Compressed"
        case .other: "Other"
        }
    }

    /// How much of the one data blue (SP76) the category's block keeps, the rest taken from the track: never a hue of its own.
    var shade: Double {
        switch self {
        case .apps: 1
        case .agents: 0.68
        case .macOS: 0.44
        case .tools: 0.28
        case .compressed: 0.20
        case .other: 0.14
        }
    }

    /// Folders whose executables are macOS's own.
    static let macOSRoots = ["/System/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/", "/sbin/", "/bin/", "/Library/Apple/", "/private/var/"]

    /// A group's category: a bundle outside the system folders is an app, a system app is macOS, a command-line tool under the home
    /// folder is a tool. A process with no bundle and no home folder is macOS when its path is a system one or when nothing can be read
    /// of it (no path), and Other when it lives somewhere else (`/opt/homebrew`). The folded Agents tile is `.agents`, never read here.
    static func of(kind: AppGroupKind, executable: String?) -> StatsCategory {
        switch kind {
        case .app: return .apps
        case .system: return .macOS
        case .tool: return .tools
        case .unknown:
            guard let executable, executable.hasPrefix("/") else { return .macOS }
            return macOSRoots.contains { executable.hasPrefix($0) } ? .macOS : .other
        }
    }

    static func of(_ group: AppGroup) -> StatsCategory {
        of(kind: group.kind, executable: group.members.lazy.compactMap(\.executablePath).first)
    }
}

/// A measure split by category, in the measure's own unit (CPU: percent of the whole Mac).
struct StatsSplit: Equatable {
    struct Share: Equatable, Identifiable {
        let category: StatsCategory
        let value: Double
        var id: StatsCategory { category }
    }

    /// Those that read at least `hiddenBelow`, in the legend's order: a category at zero is not shown.
    let shares: [Share]
    /// The whole: what the verdict says.
    let total: Double

    /// A share under this reads `0.0` on the legend: it is hidden.
    static let hiddenBelow = 0.05

    /// `parts` are the figures read; `remainder` takes whatever of `partsTotal` they do not hold (CPU's macOS also takes what no tile
    /// reads). `partsTotal` is the whole the parts were read against (the list read's own machine total); it defaults to `total`. Parts
    /// that add up to more than `partsTotal` are scaled down together; then every share is scaled by `total / partsTotal`, so the shares
    /// keep the parts' proportions, always add up to `total` (what the verdict says), and none is negative. `nil` without a positive,
    /// finite `total`.
    init?(parts: [(category: StatsCategory, value: Double)], total: Double, partsTotal: Double? = nil, remainder: StatsCategory) {
        guard total.isFinite, total > 0 else { return nil }
        let base = partsTotal.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? total
        var sums = Dictionary(uniqueKeysWithValues: StatsCategory.allCases.map { ($0, 0.0) })
        for part in parts where part.value.isFinite && part.value > 0 { sums[part.category, default: 0] += part.value }
        let listed = sums.values.reduce(0, +)
        if listed > base {
            for key in sums.keys { sums[key] = (sums[key] ?? 0) * base / listed }
        } else {
            sums[remainder, default: 0] += base - listed
        }
        let scale = total / base
        for key in sums.keys { sums[key] = (sums[key] ?? 0) * scale }
        shares = StatsCategory.allCases.compactMap { category in
            let value = sums[category] ?? 0
            return value >= Self.hiddenBelow ? Share(category: category, value: value) : nil
        }
        self.total = total
    }

    func value(of category: StatsCategory) -> Double? { shares.first { $0.category == category }?.value }

    /// A chosen category that no longer reads (it fell to zero) filters nothing: the legend shows `All` again.
    func effective(_ selected: StatsCategory?) -> StatsCategory? {
        selected.flatMap { value(of: $0) == nil ? nil : $0 }
    }

    /// The category a page stores: one that fell to zero is cleared for good, so it never filters again when its share comes back. With
    /// no split read, the choice stays as it was.
    static func kept(_ selected: StatsCategory?, in split: StatsSplit?) -> StatsCategory? {
        split.map { $0.effective(selected) } ?? selected
    }
}

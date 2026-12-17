import Foundation
import TinyEngine

/// Every threshold RAM's cards decide with, named once (RA1-RA6). Memory is counted in
/// binary units, as `ResourceFormat.bytes` writes it.
enum RAMRules {
    static let mebibyte = 1_048_576.0
    static let gibibyte = 1_073_741_824.0
    /// RA4: at or above this many MB a minute an app counts as growing (the mock's 20).
    static let growingMBPerMinute = 20.0
    /// RA5: a 5-minute change at or above this is red; below it only a fall is coloured (green).
    static let redChange = 150 * mebibyte
    /// RA6: Used moved by less than this over the hour is `steady`.
    static let steadyUsed = 0.5 * gibibyte
    /// RA1: swap moved by less than this over the hour is `no change`.
    static let steadySwap = 64 * mebibyte
    /// RA3: a session at or above this CPU percent now is working; the rest are idle (the Agents page's split, AG4).
    static let workingCPU = 5.0
    /// RA5: a tile's 5-minute change reads `—` until its series spans five minutes, less the gap that ends a line, so it never shows a
    /// change over a shorter stretch as the 5-minute one.
    static var fullChangeSpan: TimeInterval { ResourceSeries.window - ResourceSeries.gapThreshold }
    /// RA3: the biggest moves Free up lists.
    static let moves = 3
    /// RA4: the growers listed under the fastest one, and the muted rows of the calm state.
    static let runnersUp = 2
    static let calmListed = 3
    /// RA1 and RA6: a change over the record needs at least this long a stretch, or it is not claimed.
    static let minimumChangeSpan: TimeInterval = 300
    static let hour: TimeInterval = 3600
    /// A stretch this close to the hour is called `1 h`; a shorter one says its real length.
    static let wholeHour: TimeInterval = 3300

    /// From this size a figure is written in GB with one decimal, as the mock does (`4.1 GB`); below it in whole MB.
    static let gigabyteFloor = 0.1 * gibibyte

    static func megabytes(_ bytes: Double) -> Int { Int((abs(bytes) / mebibyte).rounded()) }

    /// `4.1` and `GB`, or `780` and `MB`.
    static func sizeParts(_ bytes: UInt64) -> (number: String, unit: String) {
        let value = Double(bytes)
        return value >= gigabyteFloor ? (ResourceFormat.decimal(value / gibibyte, digits: 1), "GB") : (String(megabytes(value)), "MB")
    }

    static func size(_ bytes: UInt64) -> String {
        let parts = sizeParts(bytes)
        return "\(parts.number) \(parts.unit)"
    }

    /// `1 h`, or the real length of a shorter stretch (`23 min`).
    static func spanText(_ span: TimeInterval) -> String { span >= wholeHour ? "1 h" : ResourceFormat.span(span) }
}

/// One block of `Where it went`: a category of CP9 and what it holds.
struct RAMBlock: Identifiable, Equatable {
    let category: StatsCategory
    let bytes: UInt64
    /// What the block names inside: Agents its sessions, macOS its wired memory (`nil`: nothing to add).
    var note: String?
    /// The logos of the tools running, for the Agents block.
    var tools: [AgentTool] = []

    var id: String { category.rawValue }
    var name: String { category.title }
}

/// RA2 (SP99): the used memory split by category, whose figures add up to it. What no read group holds lands in macOS; groups that add
/// up to more than the used figure are scaled down together, so no block is ever negative (`StatsSplit`).
struct RAMComposition: Equatable {
    let used: UInt64
    /// In the legend's order (`StatsCategory.allCases`); a category under `StatsSplit.hiddenBelow` GB has no block.
    let blocks: [RAMBlock]
    let split: StatsSplit

    init?(ram: OverviewRAM, apps: [AppGroup], agents: RAMAgents?) {
        guard let parts = ram.parts else { return nil }
        let gibibyte = RAMRules.gibibyte
        var held: [(category: StatsCategory, value: Double)] = [(.macOS, Double(parts.wired) / gibibyte), (.compressed, Double(parts.compressed) / gibibyte)]
        if let agents { held.append((.agents, Double(agents.bytes) / gibibyte)) }
        held += apps.compactMap { group in group.memoryBytes.map { (StatsCategory.of(group), Double($0) / gibibyte) } }
        guard let split = StatsSplit(parts: held, total: Double(ram.used) / gibibyte, remainder: .macOS) else { return nil }
        used = ram.used
        self.split = split
        blocks = split.shares.map { share in
            let bytes = UInt64((share.value * gibibyte).rounded())
            var block = RAMBlock(category: share.category, bytes: bytes)
            switch share.category {
            case .agents:
                if let agents { block.note = "\(agents.count) session\(agents.count == 1 ? "" : "s")"; block.tools = agents.tools }
            case .macOS: if parts.wired > 0 { block.note = "Wired \(RAMRules.sizeParts(parts.wired).number) · system apps" }
            default: break
            }
            return block
        }
    }

    static func larger(_ a: AppGroup, _ b: AppGroup) -> Bool {
        let (left, right) = (a.memoryBytes ?? 0, b.memoryBytes ?? 0)
        return left != right ? left > right : a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    var total: UInt64 { blocks.reduce(0) { $0 + $1.bytes } }
}

/// The live sessions folded into one `Agents · N` (BL3): their summed memory, the tools running, and which are idle (RA3).
struct RAMAgents: Equatable {
    let name: String
    let count: Int
    let tools: [AgentTool]
    let bytes: UInt64
    let idleCount: Int
    let idleBytes: UInt64

    /// `nil` without a live session.
    init?(sessions: [AgentSession]) {
        guard !sessions.isEmpty else { return nil }
        let table = ResourceTable(sessions: sessions, groups: [], processes: [], current: true)
        name = ResourceTable.agentsName(count: sessions.count)
        count = sessions.count
        tools = table.toolsRunning
        bytes = table.agentsUsage?.memoryBytes ?? 0
        // A session whose CPU is unread is neither working nor idle: it is left out of the move, never guessed.
        let idle = sessions.filter { ($0.usage.cpuPercent ?? .infinity) < RAMRules.workingCPU }
        idleCount = idle.count
        idleBytes = idle.reduce(0) { $0 + ($1.usage.memoryBytes ?? 0) }
    }
}


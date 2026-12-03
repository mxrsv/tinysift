import Foundation

/// The Storage scanning dial (W4): the top-level entries core has
/// finished, each in the slot of its `completed` count. Core counts from parallel threads and Swift relays every event
/// through its own task, so an event can land late, twice or after a later one; the slot keeps finish order regardless.
struct StorageDial: Equatable, Sendable {
    /// Up to this many entries the ring has one tick per entry; above it the ring fills by fraction (provisional).
    static let tickCap: UInt64 = 60
    /// The longest name shown beside the ring, in characters; a longer one loses its middle.
    static let nameLimit = 28

    /// The folder being scanned.
    let root: String
    /// Every entry of `root`, files included; nil until core's first event.
    private(set) var total: UInt64?
    /// The highest slot received: at least this many entries have finished.
    private(set) var completed: UInt64 = 0
    /// Finished entries' paths by slot, 1 being the first to finish.
    private(set) var finished: [UInt64: String] = [:]

    init(root: String) { self.root = root }

    /// Takes one core event. The first (`completed` 0) carries the total and a status line, not a path.
    mutating func record(completed slot: UInt64, total: UInt64?, message: String) {
        if let total { self.total = total }
        guard slot > 0 else { return }
        finished[slot] = message
        completed = max(completed, slot)
    }

    /// One tick per entry, or nil when the ring fills by fraction (above the cap) or there is no total yet.
    var ticks: Int? { total.flatMap { $0 <= Self.tickCap ? Int($0) : nil } }

    /// How far round the ring the scan is, 0 to 1; 0 without a total.
    var fraction: Double {
        guard let total, total > 0 else { return 0 }
        return min(Double(completed) / Double(total), 1)
    }

    /// The newest finished entry's name, as the dial shows it.
    var newest: String? { finished[completed].map { Self.name($0, root: root) } }

    /// `~/name` when the root is the home folder, otherwise the entry's own name.
    static func name(_ path: String, root: String, home: String = NSHomeDirectory()) -> String {
        let name = (path as NSString).lastPathComponent
        let shown = root == home ? "~/\(name)" : name
        guard shown.count > nameLimit else { return shown }
        let tail = (nameLimit - 1) / 2
        return "\(shown.prefix(nameLimit - 1 - tail))…\(shown.suffix(tail))"
    }
}

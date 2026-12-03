import Foundation
import TinyEngine

/// One process of the detail panel, with what the grouping needs: its line (name, PID, actions), the role core read for it and the
/// page's measure (CPU percent or memory bytes), `nil` when unread.
struct ProcessKindMember: Equatable, Sendable {
    let line: StatsDetailLine
    let role: FfiProcessRole?
    let value: Double?
}

/// A row of the panel's list (PD-U02): the app's own process, the processes of one kind, or one process where the list is not grouped.
struct ProcessKindGroup: Equatable, Identifiable, Sendable {
    enum Key: Hashable, Sendable {
        case app
        case kind(ProcessKind)
        case process(ProcessIdentity)
    }

    let key: Key
    /// Largest first by the page's measure, unread last; a session keeps its tree order.
    let members: [ProcessKindMember]

    var id: Key { key }
    var count: Int { members.count }
    /// The members' measure added up; `nil` when none of them was read.
    var value: Double? {
        let known = members.compactMap(\.value)
        return known.isEmpty ? nil : known.reduce(0, +)
    }
    /// Some members were read and some were not: the sum is a floor.
    var partial: Bool { value != nil && members.contains { $0.value == nil } }
}

/// Turns the panel's processes into its rows (PD-U02, `[I 1]`, `[I 4]`, `[I 5]`). Pure: the checks read it.
enum ProcessKindGroups {
    /// `[I 1]`: an app is grouped by kind from this many processes.
    static let minimumProcesses = 5

    /// What the panel is open on: an app (or one background process), a `×N` fold of one executable, or an agent session's tree.
    /// `rolesRead` is false until the panel's first PID read returned for the app: until then its kinds are unknown, so it keeps one line
    /// per process rather than draw every process as `Background`.
    enum Context: Equatable, Sendable {
        case app(browser: Bool, rolesRead: Bool = true)
        case fold
        case session
    }

    static func groupsByKind(_ context: Context, count: Int) -> Bool {
        guard case .app(_, let rolesRead) = context else { return false }
        return rolesRead && count >= minimumProcesses
    }

    /// The rows, ordered by the measure. An app of five or more processes groups by kind, its own process on a line of its own; a fold,
    /// a session and a smaller app keep one line per process, the session in its tree order.
    static func make(_ members: [ProcessKindMember], context: Context) -> [ProcessKindGroup] {
        guard case .app(let browser, _) = context, groupsByKind(context, count: members.count) else {
            let singles = members.map { ProcessKindGroup(key: .process($0.line.identity), members: [$0]) }
            return context == .session ? singles : byValue(singles, \.value)
        }
        var order: [ProcessKindGroup.Key] = []
        var buckets: [ProcessKindGroup.Key: [ProcessKindMember]] = [:]
        for member in members {
            let key: ProcessKindGroup.Key = member.line.isApp ? .app : .kind(ProcessKind.of(member.role, browser: browser))
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(member)
        }
        return byValue(order.map { ProcessKindGroup(key: $0, members: byValue(buckets[$0] ?? [], \.value)) }, \.value)
    }

    /// `[I 4]`: while the pointer is inside the panel, rows keep the order they had when it entered; a row that appeared since goes
    /// after them in measure order, and one that emptied is gone. `order` is `nil` once the pointer left: the measure's order.
    /// The same holds an open group's processes by identity, so the line under the pointer keeps its PID.
    static func holding<Item, Key: Hashable>(_ items: [Item], key: (Item) -> Key, order: [Key]?) -> [Item] {
        guard let order else { return items }
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let held = items.filter { place[key($0)] != nil }.sorted { place[key($0)] ?? 0 < place[key($1)] ?? 0 }
        return held + items.filter { place[key($0)] == nil }
    }

    /// `[I 5]`: the rows still open after a refresh: those the user opened that still hold two processes or more, by kind, so a group
    /// that emptied closes.
    static func expanded<Item>(_ open: Set<ProcessKindGroup.Key>, in items: [Item], key: (Item) -> ProcessKindGroup.Key,
                               count: (Item) -> Int) -> Set<ProcessKindGroup.Key> {
        open.intersection(items.filter { count($0) > 1 }.map(key))
    }

    /// Largest first, unread last; equal ones keep the order they came in.
    private static func byValue<Item>(_ items: [Item], _ value: (Item) -> Double?) -> [Item] {
        items.enumerated().sorted { a, b in
            switch (value(a.element), value(b.element)) {
            case let (left?, right?) where left != right: left > right
            case (.some, nil): true
            case (nil, .some): false
            default: a.offset < b.offset
            }
        }
        .map(\.element)
    }
}

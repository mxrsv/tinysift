import Foundation
import TinyEngine

struct AppDescriptor: Equatable, Sendable {
    let bundlePath: String
    let name: String
}

/// What a group is, for its mark on the stats pages (CP4, SP85, SP86): an app, a system app (`macOS`), a command-line tool marked by
/// its folder, or a process nobody owns (the neutral mark).
enum AppGroupKind: Hashable, Sendable {
    case app
    /// A bundle under one of `systemRoots`.
    case system
    /// No bundle, an executable under the home folder: the first directory under it (`actions-runner`).
    case tool(folder: String)
    case unknown

    static let systemRoots = ["/System/Library/CoreServices/", "/System/Applications/"]
    /// Read once: groups are built on every sample.
    static let home = NSHomeDirectory()

    static func of(bundlePath: String?, executable: String?, home: String) -> AppGroupKind {
        if let bundlePath {
            return systemRoots.contains { bundlePath.hasPrefix($0) } ? .system : .app
        }
        // Plain string work: every group is built on every sample.
        let prefix = home.hasSuffix("/") ? home : home + "/"
        guard prefix.count > 1, let executable, executable.hasPrefix(prefix) else { return .unknown }
        let rest = executable.dropFirst(prefix.count).split(separator: "/")
        // The folder must be a directory under home, not the executable itself sitting in home.
        guard rest.count > 1, rest[0] != "..", rest[0] != "." else { return .unknown }
        return .tool(folder: String(rest[0]))
    }
}

struct AppGroup: Identifiable {
    let id: String
    let name: String
    let bundlePath: String?
    let members: [FfiProcessInfo]
    let kind: AppGroupKind
    /// How many same-name groups without a bundle were folded into this one (`×N`, SP86); 1 when none were.
    let folded: Int
    /// Totals are summed once: every tick sorts, filters and records history by them.
    let measuredCPUCount: Int
    let cpuPercent: Double?
    let measuredMemoryCount: Int
    /// Nil when no member was read, or when the sum would overflow.
    let memoryBytes: UInt64?

    init(id: String, name: String, bundlePath: String?, members: [FfiProcessInfo], kind: AppGroupKind? = nil, folded: Int = 1,
         home: String = AppGroupKind.home) {
        self.id = id
        self.name = name
        self.bundlePath = bundlePath
        self.members = members
        self.kind = kind ?? AppGroupKind.of(bundlePath: bundlePath, executable: members.first?.executablePath, home: home)
        self.folded = folded
        let cpu = members.compactMap { row -> Double? in
            guard row.cpuMeasured, let value = row.cpuPercent, value.isFinite, value >= 0 else { return nil }
            return Double(value)
        }
        measuredCPUCount = cpu.count
        cpuPercent = cpu.isEmpty ? nil : cpu.reduce(0, +)
        let memory = members.compactMap(\.memoryBytes)
        measuredMemoryCount = memory.count
        var total: UInt64? = memory.isEmpty ? nil : 0
        for bytes in memory {
            guard let sum = total else { break }
            let addition = sum.addingReportingOverflow(bytes)
            total = addition.overflow ? nil : addition.partialValue
        }
        memoryBytes = total
    }

    var isApplication: Bool { bundlePath != nil }
    /// Some, but not all, members were measured: the total is a floor.
    var cpuIsPartial: Bool { cpuPercent != nil && measuredCPUCount < members.count }
    var memoryIsPartial: Bool { memoryBytes != nil && measuredMemoryCount < members.count }
    var cpuText: String {
        guard let cpuPercent else { return measuredMemoryCount == 0 ? "Unavailable" : "Warming up" }
        return ResourceFormat.percent(cpuPercent, digits: 1) + (cpuIsPartial ? " · partial" : "")
    }
    var memoryText: String {
        guard let memoryBytes else { return "Unavailable" }
        return ResourceFormat.bytes(Double(memoryBytes)) + (memoryIsPartial ? " · partial" : "")
    }
    func matches(_ query: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query) || members.contains {
            $0.name.localizedCaseInsensitiveContains(query) || String($0.pid).contains(query)
                || ($0.user?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }
}

enum AppGroups {
    private static let maximumParentDepth = 64

    /// Lexical bundle boundary only: nested helper bundles belong to their outer application.
    static func bundlePath(for executable: String?) -> String? {
        // Most processes are not in a bundle; standardizing can drop components but never makes ".app" text appear.
        guard let executable, executable.hasPrefix("/"), executable.range(of: ".app", options: .caseInsensitive) != nil else { return nil }
        let components = URL(filePath: executable, directoryHint: .notDirectory).standardizedFileURL.pathComponents
        guard let end = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        return NSString.path(withComponents: Array(components.prefix(through: end)))
    }

    /// The name a bundle path shows when macOS supplies none: the bundle's file name without `.app`.
    static func displayName(bundlePath: String) -> String { ((bundlePath as NSString).lastPathComponent as NSString).deletingPathExtension }

    static func make(_ rows: [FfiProcessInfo], catalog: [ProcessIdentity: AppDescriptor] = [:], home: String = AppGroupKind.home) -> [AppGroup] {
        let byPID = Dictionary(rows.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let seeds = Dictionary(uniqueKeysWithValues: rows.compactMap { row -> (ProcessIdentity, AppDescriptor)? in
            if let path = bundlePath(for: row.executablePath) {
                let metadata = catalog[row.identity]
                let name: String
                if let metadata, metadata.bundlePath == path { name = metadata.name }
                else { name = AppGroups.displayName(bundlePath: path) }
                return (row.identity, AppDescriptor(bundlePath: path, name: name))
            }
            return catalog[row.identity].map { (row.identity, $0) }
        })
        let assignments = rows.map { row in
            (row, responsibleApp(row, seeds: seeds, byPID: byPID) ?? resolve(row, seeds: seeds, byPID: byPID))
        }
        let grouped = Dictionary(grouping: assignments) { row, app in
            app.map { "app:\($0.bundlePath)" } ?? "process:\(row.pid):\(row.startTime)"
        }
        return foldingSameName(grouped.map { id, entries in
            let sorted = entries.sorted { $0.0.pid < $1.0.pid }
            let app = sorted.compactMap(\.1).first
            return AppGroup(id: id, name: app?.name ?? sorted[0].0.name,
                            bundlePath: app?.bundlePath, members: sorted.map(\.0), home: home)
        })
    }

    /// The app macOS holds responsible for a process with no bundle of its own (an XPC service, a video decoder), when that
    /// responsible process is in the same sample with the same start time, the same owner, and seeds an app (SP85, DA-core2). `nil`
    /// otherwise, and the parent chain decides as before: core answers nothing when macOS does.
    private static func responsibleApp(_ process: FfiProcessInfo, seeds: [ProcessIdentity: AppDescriptor],
                                       byPID: [UInt32: FfiProcessInfo]) -> AppDescriptor? {
        guard seeds[process.identity] == nil, let pid = process.responsiblePid, let start = process.responsibleStartTime,
              let owner = byPID[pid], owner.startTime == start, start > 0,
              let user = process.user, user == owner.user else { return nil }
        return seeds[owner.identity]
    }

    /// Groups without a bundle that share a name and an owner fold into one, named once with a count (`×N`, SP86), so nine
    /// `mdworker_shared` workers read as one tile. Their figures add up and every process still counts once. A group with a bundle
    /// never folds, and a lone group keeps its own id; a fold is keyed by name and owner, so it keeps its id while workers come and go.
    static func foldingSameName(_ groups: [AppGroup]) -> [AppGroup] {
        let key = { (group: AppGroup) in "\(group.name)\u{0}\(group.members.first?.user ?? "")" }
        let background = Dictionary(grouping: groups.filter { $0.bundlePath == nil }, by: key)
        let single = Set(background.values.filter { $0.count == 1 }.flatMap { $0.map(\.id) })
        let folded = background.values.filter { $0.count > 1 }.map { same in
            let kinds = Set(same.map(\.kind))
            // One kind for the fold: the shared one, or the neutral mark when they differ.
            return AppGroup(id: "folded:\(key(same[0]))", name: same[0].name, bundlePath: nil,
                            members: same.flatMap(\.members).sorted { $0.pid < $1.pid },
                            kind: kinds.count == 1 ? same[0].kind : .unknown, folded: same.reduce(0) { $0 + $1.folded })
        }
        return groups.filter { $0.bundlePath != nil || single.contains($0.id) } + folded
    }

    private static func resolve(_ process: FfiProcessInfo, seeds: [ProcessIdentity: AppDescriptor],
                                byPID: [UInt32: FfiProcessInfo]) -> AppDescriptor? {
        var current = process
        var visited = Set<ProcessIdentity>()
        for _ in 0..<maximumParentDepth {
            guard visited.insert(current.identity).inserted else { return nil }
            if let ownApp = seeds[current.identity] { return ownApp }
            guard let parentPID = current.parentPid, let parent = byPID[parentPID],
                  let owner = current.user, owner == parent.user,
                  current.startTime > 0, parent.startTime > 0, parent.startTime <= current.startTime else { return nil }
            current = parent
        }
        return nil
    }
}

extension AppGroup {
    /// The marks of a process with no icon of its own (SP86), never a blank; by kind and filled since 2026-11-22 (the owner's call):
    /// a gear for one of macOS's own services, a command line for a tool and for anything else. The kind is the one the table's tabs
    /// sort by (`StatsCategory.of`).
    static let serviceSymbol = "gearshape.fill", neutralSymbol = "terminal.fill"

    /// The mark a tile draws (CP4): the app's icon, or its kind's mark for a group with no bundle.
    var mark: StatsRowIcon {
        if let bundlePath { return .item(.app(bundlePath: bundlePath)) }
        return .item(.symbol(StatsCategory.of(self) == .macOS ? Self.serviceSymbol : Self.neutralSymbol))
    }

    /// The words beside a tile's name (CP4, SP85): `macOS` for a system app, a command-line tool's folder; `nil` otherwise.
    var tag: String? {
        switch kind {
        case .system: "macOS"
        case .tool(let folder): folder
        case .app, .unknown: nil
        }
    }

    /// The earliest known member start, as a Unix time. A member that does not report one (0) never wins.
    var earliestStart: Int64? {
        let known = members.map(\.startTime).filter { $0 > 0 }
        return known.min().map { Int64($0) }
    }

    /// True when at least one member reports no start, so `earliestStart` is the earliest of the known ones only.
    var hasUnknownStart: Bool { members.contains { $0.startTime == 0 } }

    /// Members with the busiest (CPU) or largest (memory) first and unknown values last; PID breaks ties.
    func members(sortedBy sort: AppState.Sort) -> [FfiProcessInfo] {
        let value: (FfiProcessInfo) -> Double? = switch sort {
        case .cpu: { $0.cpuMeasured ? $0.cpuPercent.map { Double($0) } : nil }
        case .memory: { $0.memoryBytes.map { Double($0) } }
        case .name: { _ in nil }
        }
        return members.sorted { a, b in
            switch (value(a), value(b)) {
            case let (x?, y?) where x != y: return x > y
            case (.some, .none): return true
            case (.none, .some): return false
            default: return a.pid < b.pid
            }
        }
    }
}

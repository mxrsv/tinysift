import Foundation

// One JSON file per scan and per change of the user's files that goes through `Engine`, for a development build that is being tested on a
// real Mac: what a scan found, what a change was about to take, and what it did. `Engine` is the app's only way to core, so a feature
// that deletes, moves or replaces something is in here once its `Engine` method names itself. The files hold paths: they stay in the
// folder the app names and are never sent anywhere.
//
// Public API
//   EngineLog        the folder, whether it is on, and `run`, which wraps one call
//   EngineLog.Call   a call's name, its kind and its input
//   LogValue         a record of core as JSON, field by field

/// Writes are filed on one serial queue, which also owns `plans`; scans on another, so a long scan file never holds up a change.
public final class EngineLog: @unchecked Sendable {
    public struct Call: Sendable {
        enum Kind: Equatable {
            /// Reads only. Its file is written after the answer is on its way.
            case scan
            /// Kept in memory for the write that spends it (`plans`); only a failure writes a file.
            case preview
            /// Changes the user's files. `plan` is the ID (`planID`) of the preview or scan it spends.
            case write(plan: String?)
        }

        let name: String
        let kind: Kind
        let input: [String: any Sendable]

        public static func scan(_ name: String, _ input: [String: any Sendable] = [:]) -> Call { Call(name: name, kind: .scan, input: input) }
        public static func preview(_ name: String, _ input: [String: any Sendable] = [:]) -> Call { Call(name: name, kind: .preview, input: input) }
        public static func write(_ name: String, plan: String? = nil, _ input: [String: any Sendable] = [:]) -> Call {
            Call(name: name, kind: .write(plan: plan), input: input)
        }
    }

    /// The newest files kept: scans for each operation, writes in all. A scan never pushes a write out.
    static let keptScans = 10
    static let keptWrites = 200
    /// Items of one list a scan's file holds; it says how many it left out. A write's lists are whole.
    static let scanListLimit = 3000

    public let directory: URL
    private let isOn: @Sendable () -> Bool
    private let queue = DispatchQueue(label: "app.tinysift.engine.log", qos: .utility)
    private let scanQueue = DispatchQueue(label: "app.tinysift.engine.log.scans", qos: .utility)
    /// The last answers a write can spend, oldest first: read into JSON only when one does. Touched on `queue` only.
    private var plans: [(operation: String, id: String, answer: any Sendable)] = []

    public init(directory: URL, isOn: @escaping @Sendable () -> Bool) {
        self.directory = directory
        self.isOn = isOn
    }

    /// Runs `work` and logs it; its answer and its error pass through as they are, and a log that cannot be written changes nothing.
    /// A write's file is on disk before `work` starts, with everything it was asked to take, so a crash halfway still leaves the list.
    public func run<T: Sendable>(_ call: Call, _ work: () throws -> T) throws -> T {
        guard isOn() else { return try work() }
        let start = Date()
        var plan: LogValue?
        let file = Self.name(for: call, at: start)
        if case .write(let id) = call.kind {
            plan = queue.sync {
                // Not kept: the log was turned on after the preview, or too many came since.
                let plan = id.map { id in plans.last { $0.id == id }.map { LogValue.reflecting($0.answer, limit: nil) } ?? .text("not kept") }
                write(record(call, start: start, plan: plan, state: "running"), to: file)
                return plan
            }
        }
        do {
            let answer = try work()
            finish(call, start: start, plan: plan, file: file, answer: answer, error: nil)
            return answer
        } catch {
            finish(call, start: start, plan: plan, file: file, answer: nil, error: String(describing: error))
            throw error
        }
    }

    /// Waits for the files of finished scans.
    public func flush() { scanQueue.sync {} }

    private func finish(_ call: Call, start: Date, plan: LogValue?, file: String, answer: (any Sendable)?, error: String?) {
        let seconds = Date().timeIntervalSince(start)
        let isWrite = if case .write = call.kind { true } else { false }
        if !isWrite, let answer, let id = Self.planID(of: answer, from: call.name) {
            queue.sync {
                // Eight of each operation: previews made while the user ticks never push out another page's scan or its open question.
                let earlier = plans.filter { $0.operation == call.name }.suffix(7).map(\.id)
                plans.removeAll { $0.operation == call.name && !earlier.contains($0.id) }
                plans.append((call.name, id, answer))
            }
        }
        if call.kind == .preview, error == nil { return }
        let work: @Sendable () -> Void = { [self] in
            let result = answer.map { LogValue.reflecting($0, limit: isWrite ? nil : Self.scanListLimit) }
            write(record(call, start: start, plan: plan, state: error == nil ? "finished" : "failed", seconds: seconds, result: result, error: error),
                  to: file)
            prune(writes: isWrite)
        }
        if isWrite { queue.sync(execute: work) } else { scanQueue.async(execute: work) }
    }

    /// The ID a write names `answer` by: its preview or listing ID, or `<operation>-<generation>` for a scan that is spent by generation.
    /// Looks through an optional and a case's values, not into lists or nested records.
    private static func planID(of answer: Any, from operation: String) -> String? {
        let mirror = Mirror(reflecting: answer)
        for child in mirror.children {
            if child.label == "previewId" || child.label == "listingId" { return child.value as? String }
            if child.label == "generation" { return "\(operation)-\(child.value)" }
        }
        guard mirror.displayStyle == .optional || mirror.displayStyle == .enum || mirror.displayStyle == .tuple else { return nil }
        for child in mirror.children {
            if let id = planID(of: child.value, from: operation) { return id }
        }
        return nil
    }

    private func record(_ call: Call, start: Date, plan: LogValue?, state: String, seconds: Double? = nil, result: LogValue? = nil,
                        error: String? = nil) -> LogValue
    {
        var fields: [String: LogValue] = [
            "operation": .text(call.name), "state": .text(state), "startedAt": .text(Self.stamp(start)),
            "input": .object(call.input.mapValues { LogValue.reflecting($0, limit: nil) }),
        ]
        fields["seconds"] = seconds.map(LogValue.double)
        fields["plan"] = plan
        fields["result"] = result
        fields["error"] = error.map(LogValue.text)
        return .object(fields)
    }

    private func write(_ record: LogValue, to name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(record) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    /// The files this log named, oldest first; nothing else in the folder is listed, so nothing else is removed.
    public func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.wholeMatch(of: /\d{4}-\d\d-\d\dT\d\d-\d\d-\d\d\.\d{3}Z-(scan|write)-[A-Za-z]+-[0-9A-F]{4}\.json/) != nil }.sorted()
    }

    private func prune(writes: Bool) {
        // After the time and its dash: the kind and the operation, before the four digits.
        let groups = Dictionary(grouping: names()) { name in
            name.contains("Z-write-") ? "write" : String(name.dropFirst(25).dropLast(10))
        }
        for (group, names) in groups where (group == "write") == writes {
            for name in names.dropLast(group == "write" ? Self.keptWrites : Self.keptScans) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
    }

    /// `2026-12-25T10-21-03.123Z-write-worktreeMove-3F2A.json`: UTC, so the names sort by time.
    private static func name(for call: Call, at start: Date) -> String {
        var kind = "scan"
        if case .write = call.kind { kind = "write" }
        return "\(stamp(start))-\(kind)-\(call.name)-\(UUID().uuidString.prefix(4)).json"
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss.SSS'Z'"
        return formatter.string(from: date)
    }
}

/// A value as JSON, read field by field, so a new field of a record of core is in the log with no code here. Empty optionals are left out.
public indirect enum LogValue: Encodable, Equatable, Sendable {
    case null
    case flag(Bool)
    case integer(Int64)
    case unsigned(UInt64)
    case double(Double)
    case text(String)
    case list([LogValue])
    case object([String: LogValue])

    /// Fields that say who the user is or where they were, not what was found: a browser profile's account, name, picture and colour, and
    /// the address a file came from. `FfiBrowserProfile.name` is left out too, by its type: every other `name` is a thing's.
    static let withheld: Set<String> = ["userName", "profileName", "avatar", "highlightColor", "downloadedFrom"]

    /// `limit` is how many items of each list to keep; nil keeps all.
    static func reflecting(_ value: Any, limit: Int?) -> LogValue {
        if let text = value as? String { return .text(text) }
        if let flag = value as? Bool { return .flag(flag) }
        if let number = value as? any BinaryInteger {
            if let signed = Int64(exactly: number) { return .integer(signed) }
            return UInt64(exactly: number).map(LogValue.unsigned) ?? .text("\(number)")
        }
        if let number = value as? Double { return number.isFinite ? .double(number) : .text("\(number)") }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            return mirror.children.first.map { reflecting($0.value, limit: limit) } ?? .null
        case .collection, .set:
            var items = mirror.children.prefix(limit ?? .max).map { reflecting($0.value, limit: limit) }
            if mirror.children.count > items.count { items.append(.text("and \(mirror.children.count - items.count) more, not logged")) }
            return .list(items)
        case .struct, .tuple:
            return .object(fields(of: mirror, limit: limit))
        case .enum:
            // A case with values is `{"failed": {"detail": …}}`, one without is its name.
            guard let child = mirror.children.first, let name = child.label else { return .text("\(value)") }
            return .object([name: reflecting(child.value, limit: limit)])
        default:
            return .text("\(value)")
        }
    }

    private static func fields(of mirror: Mirror, limit: Int?) -> [String: LogValue] {
        var fields: [String: LogValue] = [:]
        for child in mirror.children {
            guard let label = child.label else { continue }
            if withheld.contains(label) || (label == "name" && mirror.subjectType == FfiBrowserProfile.self) { continue }
            let value = reflecting(child.value, limit: limit)
            if value != .null { fields[label] = value }
        }
        return fields
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .flag(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .unsigned(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        case .list(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

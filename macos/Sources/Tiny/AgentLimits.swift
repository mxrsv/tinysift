import Foundation

/// What one tool says about the account's usage limits, with when it said so. Windows are named by their length, never by
/// the slot a tool puts them in, because no slot has a documented meaning. Only the limit fields are read (spec R8); no
/// other part of a log line is decoded, so none of it can be kept.
struct AgentLimitReading: Equatable, Sendable {
    struct Window: Equatable, Sendable {
        /// Length of the window: 300 for the 5-hour window, 10080 for the weekly one.
        let minutes: Int
        /// 0 to 100 as the tool reports it.
        let usedPercent: Double
        let resetsAt: Date

        /// A window past its reset time describes the old period; the tool itself drops it, so it is never drawn as 0%.
        func isExpired(at now: Date) -> Bool { resetsAt <= now }
    }

    let tool: AgentTool
    /// Shortest window first.
    let windows: [Window]
    /// When the tool wrote the reading, as far as the source says: the event's own time for Codex, the last status line
    /// run for Claude Code.
    let readAt: Date

    /// Seconds since the reading, never negative.
    func age(at now: Date) -> TimeInterval { max(now.timeIntervalSince(readAt), 0) }

    /// The windows still in force, or `nil` when none is.
    func current(at now: Date) -> AgentLimitReading? {
        let live = windows.filter { !$0.isExpired(at: now) }
        return live.isEmpty ? nil : AgentLimitReading(tool: tool, windows: live, readAt: readAt)
    }
}

/// How a read of one source ended. A format nobody expected is not the same as nothing to read, so the screen can say
/// which it is and never invents a number.
enum AgentLimitOutcome: Equatable, Sendable {
    case reading(AgentLimitReading)
    /// The source exists but holds no limit yet: no log, no session reply so far, or an account without limits.
    case noReading
    /// Limit fields were there in a shape this build does not understand.
    case unrecognised
}

extension AgentLimitReading.Window {
    fileprivate init?(percent: Double?, minutes: Double?, resets: Double?) {
        guard let percent, let minutes, let resets, percent.isFinite, (0...100).contains(percent),
            minutes.isFinite, minutes >= 1, minutes < 1_000_000, resets.isFinite, resets > 0, resets < 4_000_000_000
        else { return nil }
        self.init(minutes: Int(minutes), usedPercent: percent, resetsAt: Date(timeIntervalSince1970: resets))
    }
}

/// A field that decodes to `nil` instead of failing the line when its type is not the expected one.
private struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(Value.self) }
}

/// Codex writes `rate_limits` into its session logs. The format is not documented, so only the three fields below are
/// decoded, from a line where they sit at `payload.rate_limits`; a message that merely mentions the word never matches.
enum CodexLimits {
    private struct Line: Decodable {
        let timestamp: Lenient<String>?
        let payload: Payload?
        struct Payload: Decodable {
            let limits: Lenient<Limits>?
            enum CodingKeys: String, CodingKey { case limits = "rate_limits" }
        }
        struct Limits: Decodable {
            let primary: Lenient<Slot>?
            let secondary: Lenient<Slot>?
        }
        struct Slot: Decodable {
            let usedPercent: Lenient<Double>?
            let windowMinutes: Lenient<Double>?
            let resetsAt: Lenient<Double>?
            enum CodingKeys: String, CodingKey {
                case usedPercent = "used_percent", windowMinutes = "window_minutes", resetsAt = "resets_at"
            }
        }
    }

    private static let marker = Data("\"rate_limits\"".utf8)

    /// What one log line says.
    private enum LineOutcome {
        /// Not a `rate_limits` line, or one with nothing to decode.
        case other
        /// `rate_limits` present but in a shape this build does not know.
        case unreadable
        /// Slots present but none usable (`unusable`), or both null, which is a real answer.
        case noWindows(unusable: Bool)
        case reading(AgentLimitReading)
    }

    private final class ParserPool: @unchecked Sendable {
        private let lock = NSLock()
        private let decoder = JSONDecoder()
        private let fractionalISO: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()
        private let plainISO: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter
        }()

        func decodeLine(from data: Data) -> Line? {
            lock.lock()
            defer { lock.unlock() }
            return try? decoder.decode(Line.self, from: data)
        }

        func parseDate(_ text: String) -> Date? {
            lock.lock()
            defer { lock.unlock() }
            return fractionalISO.date(from: text) ?? plainISO.date(from: text)
        }
    }
    private static let parsers = ParserPool()

    /// `fallbackTime` stands in for a missing event time; `nil` leaves such a line out (`.other`), since a reading must carry its own time.
    private static func inspect(_ line: Data, fallbackTime: Date?) -> LineOutcome {
        // Cheap filter before any decoding: most lines are conversation, which is never decoded.
        guard line.range(of: marker) != nil, let decoded = parsers.decodeLine(from: line),
            let wrapped = decoded.payload?.limits
        else { return .other }
        // `rate_limits` present but not an object, or a slot that is not one, is a shape this build does not know.
        guard let limits = wrapped.value else { return .unreadable }
        let slots = [limits.primary, limits.secondary].compactMap { $0 }
        let windows = slots.compactMap { slot -> AgentLimitReading.Window? in
            guard let slot = slot.value else { return nil }
            return AgentLimitReading.Window(
                percent: slot.usedPercent?.value, minutes: slot.windowMinutes?.value, resets: slot.resetsAt?.value)
        }
        // Both slots null is a real answer (no limit to report); a slot with unusable fields is not.
        if windows.isEmpty { return .noWindows(unusable: !slots.isEmpty) }
        guard let readAt = decoded.timestamp?.value.flatMap(eventTime) ?? fallbackTime else { return .other }
        return .reading(AgentLimitReading(tool: .codex, windows: windows.sorted { $0.minutes < $1.minutes }, readAt: readAt))
    }

    private static func lines(of text: Data) -> [Data.SubSequence] { text.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) }

    /// The newest reading in `text`, which is the tail of a log (its first line may be cut). Lines are tried from the
    /// end; the first one that holds a usable window wins. `fallbackTime` stands in for a missing event time.
    static func parse(tail text: Data, fallbackTime: Date) -> AgentLimitOutcome {
        var sawUnreadable = false
        for line in lines(of: text).reversed() {
            switch inspect(Data(line), fallbackTime: fallbackTime) {
            case .other: continue
            case .unreadable: sawUnreadable = true
            case .noWindows(let unusable): sawUnreadable = sawUnreadable || unusable
            case .reading(let reading): return .reading(reading)
            }
        }
        return sawUnreadable ? .unrecognised : .noReading
    }

    /// Every reading in `text` that carries its own event time, oldest first (log order). A line without a time is left out: stamping
    /// it with the file's modified time would make a new "reading" out of every write (D4).
    static func parseAll(tail text: Data) -> [AgentLimitReading] {
        lines(of: text).compactMap { line in
            guard case .reading(let reading) = inspect(Data(line), fallbackTime: nil) else { return nil }
            return reading
        }.sorted { $0.readAt < $1.readAt }
    }

    private static func eventTime(_ text: String) -> Date? {
        parsers.parseDate(text)
    }

    /// First read, then doubled up to the cap. Observed on one Mac: the last reading sat 1 to 24 KB from the end.
    static let tailSizes = [64 * 1024, 256 * 1024, 1024 * 1024]
    /// Log files looked at, newest first, when the newest holds no reading yet.
    static let maximumFiles = 4
    /// Day folders looked at, newest first: logs live in `yyyy/mm/dd`.
    static let maximumDays = 3

    /// The newest reading under `root` (`~/.codex/sessions`) and `archive` (`~/.codex/archived_sessions`, where Codex moves a
    /// session's log once it is archived, sometimes minutes after its last reply), reading only the end of at most `maximumFiles` files.
    static func latest(in root: URL, archive: URL? = nil) -> AgentLimitOutcome {
        var result = AgentLimitOutcome.noReading
        for file in newestLogs(in: root, archive: archive) {
            switch read(file) {
            case .reading(let reading): return .reading(reading)
            case .unrecognised: result = .unrecognised
            case .noReading: break
            }
        }
        return result
    }

    /// Every timestamped reading in the tail of the newest log that has any (D4's run-out projection), oldest first; empty when no
    /// log under `root` holds one. One log only: sessions of one account repeat the same figures, and one file keeps the history
    /// of one stretch of use.
    static func recentReadings(in root: URL, archive: URL? = nil) -> [AgentLimitReading] {
        for file in newestLogs(in: root, archive: archive) {
            let found = scanTail(of: file, none: [], parse: { data, _ in parseAll(tail: data) }, found: { !$0.isEmpty })
            if !found.isEmpty { return found }
        }
        return []
    }

    private static func read(_ file: (url: URL, modified: Date)) -> AgentLimitOutcome {
        scanTail(of: file, none: .noReading, parse: { parse(tail: $0, fallbackTime: $1) }, found: {
            if case .reading = $0 { true } else { false }
        })
    }

    /// Reads the end of `file` with growing tails until `found` accepts what `parse` made of one, or the whole file was read.
    private static func scanTail<Result>(of file: (url: URL, modified: Date), none: Result, parse: (Data, Date) -> Result,
                                         found: (Result) -> Bool) -> Result {
        guard let handle = try? FileHandle(forReadingFrom: file.url) else { return none }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return none }
        var outcome = none
        for want in tailSizes {
            let start = size > UInt64(want) ? size - UInt64(want) : 0
            guard (try? handle.seek(toOffset: start)) != nil, var data = try? handle.readToEnd() else { return outcome }
            // A read that starts mid-file begins inside a line, which is dropped.
            if start > 0, let cut = data.firstIndex(of: UInt8(ascii: "\n")) { data = data[data.index(after: cut)...] }
            outcome = parse(data, file.modified)
            if found(outcome) { return outcome }
            if start == 0 { break }
        }
        return outcome
    }

    private static func newestLogs(in root: URL, archive: URL?) -> [(url: URL, modified: Date)] {
        func children(_ url: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        var days: [URL] = []
        outer: for year in children(root) {
            for month in children(year) {
                for day in children(month) {
                    days.append(day)
                    if days.count == maximumDays { break outer }
                }
            }
        }
        // The archive is one flat folder that only grows; its names start with the session's date, so the newest names are enough.
        let archived = archive.map { children($0).filter { $0.pathExtension == "jsonl" }.prefix(maximumFiles) } ?? []
        let logs = (days.flatMap { day in children(day).filter { $0.pathExtension == "jsonl" } } + archived).compactMap { url -> (url: URL, modified: Date)? in
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            return (url, date)
        }
        return Array(logs.sorted { $0.modified > $1.modified }.prefix(maximumFiles))
    }
}

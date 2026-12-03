import Foundation

/// Claude Code hands its limits only to a status line command, on stdin. TinySift's part is a few lines of `sh` that run
/// first inside that command, keep `rate_limits.five_hour` and `rate_limits.seven_day` (a percentage and a reset time, four
/// numbers) in one small file, and then pass the same input on to the status line the user already had.
///
/// The two are composed in a single command string, not a second script, because the existing command may read `$PPID`
/// (the Claude Code process): a sub-shell keeps it, a child script would not.
enum ClaudeLimitsTap {
    static let fileName = "claude-code.json"
    private static let beginMark = "# tinysift:limits:begin"
    private static let endMark = "# tinysift:limits:end"
    private static let previousBegin = "# tinysift:previous:begin"
    private static let previousEnd = "# tinysift:previous:end"

    /// The writer. A sub-shell, so an early `exit` never skips the status line after it. Every value is checked to be
    /// digits and at most one dot before it is written, so nothing else from the input can reach the file; the input's
    /// other fields (transcript path, spend, model) are never named. The file is replaced in one `mv`, since Claude Code
    /// cancels a run that is still going when the next update arrives.
    private static func writer(directory: String) -> String {
        """
        (
          umask 077
          _ts_body=''
          for _ts_k in five_hour seven_day; do
            _ts_u=$(printf '%s' "$_ts_in" | plutil -extract "rate_limits.$_ts_k.used_percentage" raw -o - - 2>/dev/null) || continue
            _ts_r=$(printf '%s' "$_ts_in" | plutil -extract "rate_limits.$_ts_k.resets_at" raw -o - - 2>/dev/null) || continue
            case "$_ts_u" in [0-9]*) ;; *) continue ;; esac
            case "$_ts_r" in [0-9]*) ;; *) continue ;; esac
            case "$_ts_u$_ts_r" in *[!0-9.]*) continue ;; esac
            case "$_ts_u" in *.*.*) continue ;; esac
            _ts_body="$_ts_body,\\"$_ts_k\\":{\\"used_percentage\\":$_ts_u,\\"resets_at\\":$_ts_r}"
          done
          [ -n "$_ts_body" ] || exit 0
          _ts_dir=\(quoted(directory))
          mkdir -p "$_ts_dir" || exit 0
          printf '{"written_at":%s%s}\\n' "$(date +%s)" "$_ts_body" > "$_ts_dir/.\(fileName).$$" &&
            mv "$_ts_dir/.\(fileName).$$" "$_ts_dir/\(fileName)"
        ) >/dev/null 2>&1
        """
    }

    /// `previous` is the user's own status line command, or `nil` when they had none. Wrapping what is already wrapped
    /// returns it unchanged.
    static func wrap(previous: String?, directory: URL) -> String {
        if let previous, previous.contains(beginMark) { return previous }
        var lines = [beginMark, "_ts_in=$(cat)", writer(directory: directory.path)]
        if let previous {
            lines += ["printf '%s' \"$_ts_in\" | {", previousBegin, previous, previousEnd, "}"]
        }
        lines.append(endMark)
        return lines.joined(separator: "\n")
    }

    /// The command the user had before, from a wrapped one: `nil` when it was wrapped around nothing, or was never
    /// wrapped (then the command is theirs and `isWrapped` is false).
    static func previous(in command: String) -> String? {
        guard let start = command.range(of: previousBegin + "\n"), let end = command.range(of: "\n" + previousEnd, options: .backwards),
            start.upperBound <= end.lowerBound
        else { return nil }
        return String(command[start.upperBound..<end.lowerBound])
    }

    static func isWrapped(_ command: String) -> Bool { command.contains(beginMark) }

    /// The command is exactly what `wrap` left: TinySift's lines first and last, around one head. Another tool that wraps
    /// the whole command again (e.g. quoting it inside its own `sh -c`) keeps the tap running but moves the marks,
    /// and what sits between them is then a piece of that tool, not the user's status line. One head is enough: `wrap`
    /// never wraps a command that already holds one, so the head at the front is the only one.
    static func isPristine(_ command: String) -> Bool {
        command.hasPrefix(beginMark + "\n") && command.hasSuffix("\n" + endMark) && command.components(separatedBy: beginMark).count == 2
    }

    /// What to put back when the user turns this off.
    static func unwrap(_ command: String) -> String? { isWrapped(command) ? previous(in: command) : command }

    private static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The reading the writer left, or `.noReading` when the file does not exist yet. The reading's time is the last run
    /// that had limits to write: Claude Code's input does not say when its own figures were taken.
    static func read(_ file: URL) -> AgentLimitOutcome {
        guard let data = try? Data(contentsOf: file) else { return .noReading }
        guard let decoded = try? JSONDecoder().decode(File.self, from: data), let written = decoded.writtenAt?.value, written > 0 else {
            return .unrecognised
        }
        let slots: [(minutes: Int, slot: File.Slot?)] = [(300, decoded.fiveHour), (10080, decoded.sevenDay)]
        let windows = slots.compactMap { entry -> AgentLimitReading.Window? in
            guard let used = entry.slot?.usedPercentage, let reset = entry.slot?.resetsAt, (0...100).contains(used), reset > 0 else { return nil }
            return AgentLimitReading.Window(minutes: entry.minutes, usedPercent: used, resetsAt: Date(timeIntervalSince1970: reset))
        }
        guard !windows.isEmpty else { return .unrecognised }
        return .reading(AgentLimitReading(tool: .claudeCode, windows: windows, readAt: Date(timeIntervalSince1970: written)))
    }

    private struct File: Decodable {
        let writtenAt: Written?
        let fiveHour: Slot?
        let sevenDay: Slot?
        enum CodingKeys: String, CodingKey {
            case writtenAt = "written_at", fiveHour = "five_hour", sevenDay = "seven_day"
        }
        struct Slot: Decodable {
            let usedPercentage: Double?
            let resetsAt: Double?
            enum CodingKeys: String, CodingKey { case usedPercentage = "used_percentage", resetsAt = "resets_at" }
        }
        struct Written: Decodable {
            let value: Double?
            init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(Double.self) }
        }
    }
}

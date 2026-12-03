import Foundation

/// Limit readings: fixtures are written by hand with the fields the readers use and nothing from a real conversation.
@MainActor enum AgentLimitTests {
    static func run() throws {
        try codexLineReadsOnlyTheLimitFields()
        try codexShapesThatAreNotReadings()
        try codexLogTailFindsTheNewestReading()
        try claudeWriterKeepsFourNumbersAndNothingElse()
        try claudeWriterLeavesTheExistingStatusLineAlone()
        try wrappingCanBeUndoneExactly()
        try claudeFileReadsBack()
        try settingsEditKeepsEverythingButTheStatusLine()
        try aTapWrappedAgainByAnotherToolIsLeftAlone()
        try settingsFileIsBackedUpAndFollowsSymlinks()
        try anUnreadableSettingsFileIsLeftAlone()
        try claudeTileFollowsTheSetup()
        print("PASS: 12 limit checks (Codex line, Codex odd shapes, log tail, Claude writer, existing status line, unwrap, file, settings edit, re-wrapped tap, settings file, unreadable settings, Claude tile)")
    }

    // MARK: Codex

    private static let now = Date(timeIntervalSince1970: 1_793_700_000)

    private static func event(
        _ limits: String, time: String = "2026-11-01T16:33:10.123Z", type: String = "token_count", extra: String = ""
    ) -> String {
        "{\"timestamp\":\"\(time)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"\(type)\",\"info\":null\(extra),\"rate_limits\":\(limits)}}"
    }

    private static func slot(_ percent: String, _ minutes: Int, _ resets: String = "1793793329") -> String {
        "{\"used_percent\":\(percent),\"window_minutes\":\(minutes),\"resets_at\":\(resets)}"
    }

    private static func parse(_ lines: [String]) -> AgentLimitOutcome {
        CodexLimits.parse(tail: Data(lines.joined(separator: "\n").utf8), fallbackTime: now)
    }

    private static func reading(_ outcome: AgentLimitOutcome) -> AgentLimitReading? {
        if case .reading(let reading) = outcome { return reading }
        return nil
    }

    private static func codexLineReadsOnlyTheLimitFields() throws {
        let weekly = event("{\"limit_id\":\"codex\",\"primary\":\(slot("17.0", 10080)),\"secondary\":null,\"plan_type\":\"x\"}", extra: ",\"note\":\"ignored\"")
        let one = try require(reading(parse([weekly])), "a token_count event with a weekly slot is a reading")
        try check(one.tool == .codex && one.windows.count == 1, "one window, no invented 5-hour row")
        try check(one.windows[0].minutes == 10080 && one.windows[0].usedPercent == 17, "named by its length, value as reported")
        try check(one.windows[0].resetsAt == Date(timeIntervalSince1970: 1_793_793_329), "reset time kept")
        try check(abs(one.readAt.timeIntervalSince1970 - 1_793_550_790.123) < 0.001, "read time is the event's own time")
        try check(one.age(at: now) > 149_000 && one.age(at: Date(timeIntervalSince1970: 0)) == 0, "age counts from the event, never negative")
        let both = event("{\"primary\":\(slot("63", 10080)),\"secondary\":\(slot("5.5", 300))}")
        let two = try require(reading(parse([both])), "two windows")
        try check(two.windows.map(\.minutes) == [300, 10080], "a 5-hour window added later is found by length, whichever slot holds it")
        try check(two.windows[0].usedPercent == 5.5 && two.windows[1].usedPercent == 63, "an integer and a decimal both read")
        let expired = try require(reading(parse([both])), "reading")
        let later = Date(timeIntervalSince1970: 1_793_793_329 + 1)
        try check(expired.current(at: later) == nil, "past their reset time no window remains, and none is drawn as 0%")
        let partly = event("{\"primary\":\(slot("5", 300, "1793700100")),\"secondary\":\(slot("63", 10080))}")
        let live = try require(reading(parse([partly]))?.current(at: Date(timeIntervalSince1970: 1_793_700_200)), "weekly still live")
        try check(live.windows.map(\.minutes) == [10080], "only the expired window is dropped")
        let noTime = "{\"payload\":{\"rate_limits\":{\"primary\":\(slot("1", 300))}}}"
        try check(reading(parse([noTime]))?.readAt == now, "no event time falls back to the file's time")
    }

    private static func codexShapesThatAreNotReadings() throws {
        let message = "{\"type\":\"response_item\",\"payload\":{\"type\":\"message\",\"content\":\"the rate_limits are at 99 percent\"}}"
        try check(parse([message]) == .noReading, "a message that mentions rate_limits is not a reading")
        try check(parse([event("null")]) == .noReading, "an explicit null is no reading")
        try check(parse(["{\"payload\":{\"type\":\"token_count\"}}"]) == .noReading, "a missing key is no reading")
        try check(parse([event("{\"primary\":null,\"secondary\":null}")]) == .noReading, "no slot is no reading, not a format change")
        try check(parse([event("{\"primary\":\(slot("5", 300, "\"soon\""))}")]) == .unrecognised, "a reset time that is text is not understood")
        try check(parse([event("{\"primary\":{\"used\":5}}")]) == .unrecognised, "renamed fields are not understood")
        try check(parse([event("{\"primary\":\(slot("140", 300))}")]) == .unrecognised, "a percentage beyond 100 is not a reading")
        try check(parse([event("{\"primary\":\(slot("-1", 300))}")]) == .unrecognised, "a negative percentage is not a reading")
        try check(parse([event("\"limited\"")]) == .unrecognised, "rate_limits that is not an object is not understood")
        try check(parse([event("[1,2]")]) == .unrecognised, "nor is a list")
        try check(parse(["not json rate_limits", "{\"payload\":{\"rate_limits\":"]) == .noReading, "broken lines are skipped, not reported")
        let good = event("{\"primary\":\(slot("12", 10080))}")
        let newest = parse([good, event("{\"primary\":{\"used\":5}}")])
        try check(reading(newest)?.windows[0].usedPercent == 12, "an unreadable newer line does not hide an older reading")
        let cut = String(good.prefix(good.count / 2))
        try check(reading(parse([good, cut]))?.windows[0].usedPercent == 12, "a truncated last line falls back to the line before")
        try check(parse([cut]) == .noReading, "a truncated line alone is no reading")
        let first = event("{\"primary\":\(slot("10", 10080))}")
        let second = event("{\"primary\":\(slot("11", 10080))}", time: "2026-11-01T16:40:00Z")
        try check(reading(parse([first, message, second, message]))?.windows[0].usedPercent == 11, "the newest reading wins")
    }

    private static func codexLogTailFindsTheNewestReading() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ name: String, _ lines: [String], modified: TimeInterval) throws {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(lines.joined(separator: "\n").utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: modified)], ofItemAtPath: url.path)
        }
        let noise = String(repeating: "x", count: 900)
        let filler = (0..<400).map { _ in "{\"payload\":{\"type\":\"message\",\"content\":\"\(noise)\"}}" }
        try check(CodexLimits.latest(in: root) == .noReading, "no logs at all is no reading")
        let old = event("{\"primary\":\(slot("7", 10080))}")
        try write("2026/10/31/rollout-a.jsonl", [old, "{}"], modified: 1_000)
        try write("2026/11/01/rollout-b.jsonl", ["{\"type\":\"session_meta\"}"], modified: 2_000)
        let newer = reading(CodexLimits.latest(in: root))
        try check(newer?.windows[0].usedPercent == 7, "the newest log has no reading yet, so the one before it is used")
        // A reading about 100 KB from the end of a multi-megabyte log: found on the second, wider read.
        let deep = event("{\"primary\":\(slot("33", 10080))}")
        let tail = Array(filler.prefix(110))
        try write("2026/11/01/rollout-c.jsonl", filler + [deep] + tail, modified: 3_000)
        try check(reading(CodexLimits.latest(in: root))?.windows[0].usedPercent == 33, "a wider tail read finds a reading further back")
        // Beyond the largest read: unavailable, and the log is not read whole.
        let tooDeep = event("{\"primary\":\(slot("44", 10080))}")
        try write("2026/11/01/rollout-d.jsonl", [tooDeep] + filler + filler + filler, modified: 4_000)
        try check(reading(CodexLimits.latest(in: root))?.windows[0].usedPercent == 33, "a log with no reading in its tail is skipped for the next newest")
        try check(CodexLimits.tailSizes.last == 1024 * 1024, "the read is capped")
    }

    // MARK: Claude Code

    private static let input = """
        {"model":{"display_name":"X"},"transcript_path":"/Users/me/secret-conversation.jsonl","cwd":"/Users/me/private-repo",\
        "rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1738425600},\
        "seven_day":{"used_percentage":41,"resets_at":1738857600},\
        "spend_limit":{"used_percentage":9,"resets_at":1,"used_usd":3.5,"limit_usd":50,"period":"monthly"}}}
        """

    private struct Ran { let output: String; let status: Int32 }

    private static func sh(_ command: String, stdin: String) throws -> Ran {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", command]
        child.environment = ["PATH": "/usr/bin:/bin"]
        let inbound = Pipe(), outbound = Pipe()
        child.standardInput = inbound
        child.standardOutput = outbound
        child.standardError = outbound
        try child.run()
        inbound.fileHandleForWriting.write(Data(stdin.utf8))
        try inbound.fileHandleForWriting.close()
        let data = outbound.fileHandleForReading.readDataToEndOfFile()
        child.waitUntilExit()
        return Ran(output: String(decoding: data, as: UTF8.self), status: child.terminationStatus)
    }

    private static func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-limits-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    private static func object(_ data: Data?) throws -> [String: Any] {
        try require(data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }, "valid JSON object")
    }

    /// A tap directory for commands that are composed and never run.
    private static let tapDirectory = URL(fileURLWithPath: "/tmp/tap")

    private static func claudeWriterKeepsFourNumbersAndNothingElse() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("it's here")
        let command = ClaudeLimitsTap.wrap(previous: nil, directory: directory)
        let ran = try sh(command, stdin: input)
        try check(ran.output.isEmpty && ran.status == 0, "the writer prints nothing and succeeds: \(ran.output)")
        let file = directory.appendingPathComponent(ClaudeLimitsTap.fileName)
        let text = try String(contentsOf: file, encoding: .utf8)
        let json = try object(Data(text.utf8))
        try check(Set(json.keys) == ["written_at", "five_hour", "seven_day"], "only the two windows and a time: \(json.keys.sorted())")
        let five = try require(json["five_hour"] as? [String: Double], "five_hour numbers")
        try check(five == ["used_percentage": 23.5, "resets_at": 1_738_425_600], "five_hour carries two numbers")
        try check(!text.contains("secret") && !text.contains("private") && !text.contains("spend") && !text.contains("usd"),
                  "nothing else from the input reaches the file")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        try check(leftovers == [ClaudeLimitsTap.fileName], "the temporary file is gone: \(leftovers)")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        try check(mode == 0o600, "only the user can read it")
        let other = root.appendingPathComponent("none")
        _ = try sh(ClaudeLimitsTap.wrap(previous: nil, directory: other), stdin: "{\"model\":{}}")
        _ = try sh(ClaudeLimitsTap.wrap(previous: nil, directory: other), stdin: "not json at all")
        _ = try sh(ClaudeLimitsTap.wrap(previous: nil, directory: other), stdin: "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":\"x\",\"resets_at\":5}}}")
        try check(!FileManager.default.fileExists(atPath: other.path), "no limits in the input, or unusable ones, write nothing")
        let seven = root.appendingPathComponent("seven")
        _ = try sh(ClaudeLimitsTap.wrap(previous: nil, directory: seven),
                   stdin: "{\"rate_limits\":{\"seven_day\":{\"used_percentage\":4,\"resets_at\":99}}}")
        let onlySeven = try String(contentsOf: seven.appendingPathComponent(ClaudeLimitsTap.fileName), encoding: .utf8)
        try check(onlySeven.contains("seven_day") && !onlySeven.contains("five_hour"), "a window the tool does not report gets no entry")
    }

    private static func claudeWriterLeavesTheExistingStatusLineAlone() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("tap")
        // The shape that matters: the existing command reads $PPID, its own stdin, and sets its exit status.
        let existing = "n=$(cat | wc -c | tr -d ' ')\necho \"ppid=$PPID bytes=$n\" # a trailing comment\nexit 3"
        let bare = try sh(existing, stdin: input)
        let wrapped = try sh(ClaudeLimitsTap.wrap(previous: existing, directory: directory), stdin: input)
        try check(bare.output == wrapped.output && bare.output.hasPrefix("ppid="), "same output, same $PPID: \(bare.output) | \(wrapped.output)")
        try check(bare.status == 3 && wrapped.status == 3, "same exit status")
        try check(FileManager.default.fileExists(atPath: directory.appendingPathComponent(ClaudeLimitsTap.fileName).path),
                  "and the limits were written meanwhile")
        let broken = try sh(ClaudeLimitsTap.wrap(previous: "cat >/dev/null; echo kept", directory: directory), stdin: "{")
        try check(broken.output == "kept\n", "input that is not JSON still reaches the existing status line: \(broken.output)")
        let quoted = "echo \"it's \\\"quoted\\\" $HOME\" 'and' \"$(echo nested)\""
        let plainRun = try sh(quoted, stdin: "")
        let wrappedRun = try sh(ClaudeLimitsTap.wrap(previous: quoted, directory: directory), stdin: "")
        try check(plainRun.output == wrappedRun.output, "quotes and substitutions in the existing command survive")
    }

    private static func wrappingCanBeUndoneExactly() throws {
        let directory = tapDirectory
        // The last one carries a stray mark of its own; the last-occurrence search still returns it exactly.
        for previous in ["echo hi", "line one\nline two # note\n", "", "a 'b' \"c\" $(d) \\ e", "echo a\n# tinysift:previous:end\necho b"] {
            let wrapped = ClaudeLimitsTap.wrap(previous: previous, directory: directory)
            try check(ClaudeLimitsTap.isWrapped(wrapped) && ClaudeLimitsTap.isPristine(wrapped), "marked as wrapped, and as TinySift left it")
            try check(ClaudeLimitsTap.unwrap(wrapped) == previous, "unwrap returns \(previous.debugDescription) exactly")
            try check(ClaudeLimitsTap.wrap(previous: wrapped, directory: directory) == wrapped, "wrapping twice changes nothing")
            try check(!ClaudeLimitsTap.isPristine(deckShape(wrapped)) && ClaudeLimitsTap.isWrapped(deckShape(wrapped)), "wrapped again by another tool: in, but not as left")
        }
        let none = ClaudeLimitsTap.wrap(previous: nil, directory: directory)
        try check(ClaudeLimitsTap.isPristine(none) && ClaudeLimitsTap.unwrap(none) == nil, "a status line TinySift added alone unwraps to none")
        try check(!ClaudeLimitsTap.isPristine(deckShape(none)), "and wrapped again by another tool is not as left either")
        try check(ClaudeLimitsTap.unwrap("echo plain") == "echo plain" && !ClaudeLimitsTap.isWrapped("echo plain"), "a command that was never wrapped is theirs")
    }

    /// What an external wrapper tool makes of a status line: the whole command quoted inside its own `if … then … else sh -c … fi`.
    private static func deckShape(_ command: String) -> String {
        let quoted = "'" + command.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "if [ -x /x ]; then /x \(quoted); else sh -c \(quoted); fi"
    }

    private static func claudeFileReadsBack() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("tap/\(ClaudeLimitsTap.fileName)")
        try check(ClaudeLimitsTap.read(file) == .noReading, "no file yet is no reading")
        _ = try sh(ClaudeLimitsTap.wrap(previous: nil, directory: file.deletingLastPathComponent()), stdin: input)
        let got = try require(reading(ClaudeLimitsTap.read(file)), "the writer's file reads back")
        try check(got.tool == .claudeCode && got.windows.map(\.minutes) == [300, 10080], "5-hour and weekly, by length")
        try check(got.windows[0].usedPercent == 23.5 && got.windows[1].resetsAt == Date(timeIntervalSince1970: 1_738_857_600), "values kept")
        try check(abs(got.readAt.timeIntervalSinceNow) < 60, "read time is when the writer last ran")
        try Data("{\"written_at\":5,\"five_hour\":{\"used_percentage\":500,\"resets_at\":9}}".utf8).write(to: file)
        try check(ClaudeLimitsTap.read(file) == .unrecognised, "an out-of-range figure is not a reading")
        try Data("garbage".utf8).write(to: file)
        try check(ClaudeLimitsTap.read(file) == .unrecognised, "a file that is not JSON is not understood")
    }

    // MARK: Turning the tap on and off

    private static func settingsEditKeepsEverythingButTheStatusLine() throws {
        // Spacing, key order, a `0.1` and a value that merely says "command" are the user's; only the command string may change.
        let head = #"{"d":0.1, "permissions": {"allow":["Bash(ls:*)"]},"env":{"A":"a/b","note":"command"},"#
        let original = Data((head + "\n  " + #""statusLine": {"type":"command", "command":"echo hi", "padding":2}}"#).utf8)
        let on = try require(try ClaudeLimitsSetup.enabled(original, tapDirectory: tapDirectory), "a status line without the tap changes")
        let after = try object(on)
        let before = try object(original)
        try check((after["permissions"] as? NSDictionary) == (before["permissions"] as? NSDictionary) && (after["env"] as? NSDictionary) == (before["env"] as? NSDictionary),
                  "other settings are untouched")
        let status = try require(after["statusLine"] as? [String: Any], "status line kept")
        try check(status["padding"] as? Int == 2 && status["type"] as? String == "command", "its other keys stay")
        try check(ClaudeLimitsTap.unwrap(status["command"] as? String ?? "") == "echo hi", "the user's command is inside, exactly")
        let onText = String(decoding: on, as: UTF8.self)
        try check(onText.hasPrefix(head + "\n  " + #""statusLine": {"type":"command", "command":""#) && onText.hasSuffix(#"", "padding":2}}"#),
                  "only the command string changed; spacing, key order and 0.1 are as written: \(onText.prefix(120))")
        try check(onText.contains("a/b") && !onText.contains("a\\/b"), "slashes are not escaped")
        let again = try ClaudeLimitsSetup.enabled(on, tapDirectory: tapDirectory)
        try check(again == nil, "a second time changes nothing")
        let off = try require(try ClaudeLimitsSetup.disabled(on), "turning off changes the wrapped file")
        try check(off == original, "off gives back the same bytes")
        let untouched = try ClaudeLimitsSetup.disabled(original)
        try check(untouched == nil, "a file without the tap has nothing to turn off")

        let none = try require(try ClaudeLimitsSetup.enabled(nil, tapDirectory: tapDirectory), "no file at all gets a status line")
        let created = try require(object(none)["statusLine"] as? [String: Any], "status line created")
        try check(created["type"] as? String == "command" && ClaudeLimitsTap.isWrapped(created["command"] as? String ?? ""), "as a command with the tap")
        let gone = try require(try ClaudeLimitsSetup.disabled(none), "off after a created one")
        let leftover = try object(gone)["statusLine"]
        try check(leftover == nil, "a status line TinySift made alone goes away again")

        for broken in ["", "not json", "[1]", #"{"statusLine":"echo hi"}"#, #"{"statusLine":{"type":"command"}}"#] {
            do {
                _ = try ClaudeLimitsSetup.enabled(Data(broken.utf8), tapDirectory: tapDirectory)
                throw CheckFailure(message: "\(broken.debugDescription) must be refused")
            } catch is ClaudeLimitsSetup.Failure {}
        }
    }

    /// Another tool wrapped the whole command after TinySift did: the tap still runs inside it, so it
    /// counts as in, but its marks no longer enclose the user's status line, so `Turn off` refuses rather than unpick it.
    private static func aTapWrappedAgainByAnotherToolIsLeftAlone() throws {
        for previous in ["echo hi", nil] {
            let tap = ClaudeLimitsTap.wrap(previous: previous, directory: tapDirectory)
            let settings = try JSONSerialization.data(withJSONObject: ["model": "opus", "statusLine": ["type": "command", "command": deckShape(tap)]])
            let again = try ClaudeLimitsSetup.enabled(settings, tapDirectory: tapDirectory)
            try check(again == nil, "the tap inside another tool's wrapper still counts as in")
            for kept in [URL(fileURLWithPath: "/tmp/kept.json"), nil] {
                do {
                    _ = try ClaudeLimitsSetup.disabled(settings, kept: kept)
                    throw CheckFailure(message: "a re-wrapped tap must be refused, never unpicked")
                } catch let failure as ClaudeLimitsSetup.Failure {
                    try check(failure.message.contains("changed by another tool"), "says what happened: \(failure.message)")
                    try check(failure.message.contains(kept?.path ?? "no status line before"), "and where the user's own status line is: \(failure.message)")
                }
            }
        }
    }

    private static func settingsFileIsBackedUpAndFollowsSymlinks() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let home = root.appendingPathComponent("home")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try check(ClaudeLimitsSetup.state(home: home) == .absent, "no .claude folder, no Claude Code")
        let claude = ClaudeLimitsSetup.claudeDirectory(home)
        try fm.createDirectory(at: claude, withIntermediateDirectories: true)
        try check(ClaudeLimitsSetup.state(home: home) == .available(statusLine: false), "the folder alone is Claude Code without the tap, and without a status line")
        // A dotfiles setup: the settings file is a link into another folder.
        let target = root.appendingPathComponent("dotfiles/settings.json")
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data(#"{"model":"opus","statusLine":{"type":"command","command":"echo hi"}}"#.utf8)
        try original.write(to: target)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        try fm.createSymbolicLink(at: ClaudeLimitsSetup.settingsFile(home), withDestinationURL: target)
        try ClaudeLimitsSetup.enable(home: home)
        try check((try? fm.destinationOfSymbolicLink(atPath: ClaudeLimitsSetup.settingsFile(home).path)) == target.path, "the link is still a link")
        try check(ClaudeLimitsSetup.state(home: home) == .installed, "the target holds the tap")
        let copy = fm.contents(atPath: ClaudeLimitsSetup.backupFile(home).path)
        try check(copy == original, "a copy of the original sits outside Claude's folder")
        let mode = try fm.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int
        try check(mode == 0o600, "the file keeps its permissions")
        let reading = ClaudeLimitsSetup.limitsDirectory(home).appendingPathComponent(ClaudeLimitsTap.fileName)
        try fm.createDirectory(at: reading.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: reading)
        try ClaudeLimitsSetup.disable(home: home)
        try check(ClaudeLimitsSetup.state(home: home) == .available(statusLine: true) && !fm.fileExists(atPath: reading.path), "off restores the status line and drops the old reading")
        let back = try object(fm.contents(atPath: target.path)) as NSDictionary
        let wanted = try object(original) as NSDictionary
        try check(back.isEqual(to: wanted), "the target is back to what it was")
        try ClaudeLimitsSetup.enable(home: home)
        let firstCopy = fm.contents(atPath: ClaudeLimitsSetup.backupFile(home).path)
        try check(firstCopy == original, "turning it on again keeps the first copy")
        // Another tool wraps the whole command again on disk: Turn off refuses, names the copy, and changes nothing.
        let onDisk = try require((try object(fm.contents(atPath: target.path))["statusLine"] as? [String: Any])?["command"] as? String, "the wrapped command on disk")
        let rewrapped = try JSONSerialization.data(withJSONObject: ["model": "opus", "statusLine": ["type": "command", "command": deckShape(onDisk)]])
        try rewrapped.write(to: target)
        do {
            try ClaudeLimitsSetup.disable(home: home)
            throw CheckFailure(message: "a re-wrapped tap must be refused")
        } catch let failure as ClaudeLimitsSetup.Failure {
            try check(failure.message.contains(ClaudeLimitsSetup.backupFile(home).path), "the refusal names the copy: \(failure.message)")
        }
        try check(fm.contents(atPath: target.path) == rewrapped && ClaudeLimitsSetup.state(home: home) == .installed, "the file is untouched and the tap still counts as in")
    }

    /// SA-1: a settings file the app cannot read (root's, after `sudo claude`) is refused both ways, never replaced.
    private static func anUnreadableSettingsFileIsLeftAlone() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let home = root.appendingPathComponent("home")
        try fm.createDirectory(at: ClaudeLimitsSetup.claudeDirectory(home), withIntermediateDirectories: true)
        let file = ClaudeLimitsSetup.settingsFile(home)
        let original = Data(#"{"permissions":{"allow":["Bash(ls)"]},"env":{"A":"1"}}"#.utf8)
        try original.write(to: file)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        var refusals: [String] = []
        do { try ClaudeLimitsSetup.enable(home: home) } catch { refusals.append(error.message) }
        do { try ClaudeLimitsSetup.disable(home: home) } catch { refusals.append(error.message) }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try check(refusals.count == 2 && refusals.allSatisfy { $0.contains("could not be read") }, "both ways refuse: \(refusals)")
        try check(fm.contents(atPath: file.path) == original, "the file keeps every byte")
        try check(!fm.fileExists(atPath: ClaudeLimitsSetup.backupFile(home).path), "nothing was replaced, so no copy was needed")
        // No file at all is still Claude Code without settings: the tap gets a file of its own, and Turn off takes its line out.
        try fm.removeItem(at: file)
        try ClaudeLimitsSetup.enable(home: home)
        try check(ClaudeLimitsSetup.state(home: home) == .installed, "a missing settings file is created with the tap")
        try ClaudeLimitsSetup.disable(home: home)
        try check(ClaudeLimitsSetup.state(home: home) == .available(statusLine: false), "Turn off leaves no status line behind")
    }

    private static func claudeTileFollowsTheSetup() throws {
        func tile(_ setup: ClaudeLimitsSetup.State, _ outcome: AgentLimitOutcome = .noReading, collapsed: Bool = false) -> AgentLimitTile? {
            AgentLimitReads(claudeCode: outcome, claudeSetup: setup).tiles(at: now, offerCollapsed: collapsed).first { $0.tool == .claudeCode }
        }
        try check(tile(.absent) == nil, "no Claude Code, no Claude tile")
        guard case .offer(let collapsed, let hints)? = tile(.available(statusLine: true))?.content, !collapsed, !hints else { throw CheckFailure(message: "available asks") }
        guard case .offer(_, let warned)? = tile(.available(statusLine: false))?.content, warned else { throw CheckFailure(message: "with no status line, the ask says the hints go") }
        guard case .offer(let shrunk, _)? = tile(.available(statusLine: true), collapsed: true)?.content, shrunk else { throw CheckFailure(message: "not now shrinks the ask") }
        guard case .waiting? = tile(.installed)?.content else { throw CheckFailure(message: "installed without a reading waits") }
        let live = AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: 10, resetsAt: now.addingTimeInterval(600))], readAt: now)
        guard case .windows? = tile(.installed, .reading(live))?.content else { throw CheckFailure(message: "installed with a reading shows it") }
        try check(tile(.installed, .reading(live))?.removable == true && tile(.absent, .reading(live))?.removable == false, "only the tap's own figures can be turned off")
        try check(tile(.installed)?.removable == true && tile(.installed, .unrecognised)?.removable == true, "a tap that waits, or whose reply cannot be read, can still be turned off")
        try check(AgentLimitReads(claudeSetup: .available(statusLine: true)).tiles(at: now, note: "left alone").first?.note == "left alone", "why the last change failed reaches the tile")
        guard case .offer? = tile(.available(statusLine: true), .reading(live))?.content else { throw CheckFailure(message: "a leftover reading never hides the ask") }
        let expired = AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 300, usedPercent: 10, resetsAt: now.addingTimeInterval(-5))], readAt: now)
        guard case .waiting? = tile(.installed, .reading(expired))?.content else { throw CheckFailure(message: "a window that has reset waits for the next figures") }
    }
}

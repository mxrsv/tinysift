import Foundation

/// Puts `ClaudeLimitsTap` into Claude Code's status line command and takes it out again. This edits a file another app owns,
/// so it only ever runs on the user's request, keeps a copy of what it replaced, refuses a file it cannot parse, and changes
/// only the command string in the text: the user's key order, spacing and number spellings stay. The JSON edit is pure
/// (`Data` in, `Data` out) so a test never touches a real home.
enum ClaudeLimitsSetup {
    /// `absent`: no Claude Code on this Mac. `available`: it is there and the tap is not; `statusLine` says whether the user
    /// has one of their own, since Claude Code hides its footer hints once any is set. `installed`: the tap wraps its status line.
    enum State: Equatable, Sendable { case absent, available(statusLine: Bool), installed }

    /// The only error here, shown to the user as it is, so it says what was left alone.
    struct Failure: Error, Equatable, Sendable { let message: String }

    // MARK: Places

    static func claudeDirectory(_ home: URL) -> URL { home.appending(path: ".claude") }
    static func settingsFile(_ home: URL) -> URL { claudeDirectory(home).appending(path: "settings.json") }
    private static func support(_ home: URL) -> URL { home.appending(path: "Library/Application Support/TinySift") }
    static func limitsDirectory(_ home: URL) -> URL { support(home).appending(path: "limits") }
    /// The first copy only: turning the tap on and off again never overwrites the user's original.
    static func backupFile(_ home: URL) -> URL { support(home).appending(path: "claude-settings-before-limits.json") }

    // MARK: State

    static func state(home: URL) -> State {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: claudeDirectory(home).path, isDirectory: &isDirectory), isDirectory.boolValue else { return .absent }
        let root = FileManager.default.contents(atPath: settingsFile(home).path).flatMap { try? parse($0) }
        guard let status = root?["statusLine"] else { return .available(statusLine: false) }
        guard let command = (status as? [String: Any])?["command"] as? String, ClaudeLimitsTap.isWrapped(command) else {
            return .available(statusLine: true)
        }
        return .installed
    }

    // MARK: Pure edits

    /// The settings with the tap around their status line, or `nil` when it is already there. No file is an empty object.
    /// Only the `statusLine.command` string changes; the file is rewritten as a whole only when a status line has to be added.
    static func enabled(_ data: Data?, tapDirectory: URL) throws(Failure) -> Data? {
        var root = try data.map(parse) ?? [:]
        if let data, let existing = root["statusLine"] {
            guard let command = (existing as? [String: Any])?["command"] as? String else {
                throw Failure(message: "Claude Code's status line is not a command, so it was left alone.")
            }
            if ClaudeLimitsTap.isWrapped(command) { return nil }
            return try replacingCommand(in: data, root: root, with: ClaudeLimitsTap.wrap(previous: command, directory: tapDirectory))
        }
        root["statusLine"] = ["type": "command", "command": ClaudeLimitsTap.wrap(previous: nil, directory: tapDirectory)]
        return try serialize(root)
    }

    /// The settings with the user's own status line back, or `nil` when the tap is not there. A status line the tap was
    /// wrapped around nothing for goes away entirely. A tap another tool has since wrapped again is refused, never unpicked:
    /// `kept` is the copy that holds the user's own status line, named in the refusal, or `nil` when they had none.
    static func disabled(_ data: Data, kept: URL? = nil) throws(Failure) -> Data? {
        var root = try parse(data)
        guard let status = root["statusLine"] as? [String: Any], let command = status["command"] as? String,
            ClaudeLimitsTap.isWrapped(command)
        else { return nil }
        guard ClaudeLimitsTap.isPristine(command) else { throw Failure(message: changedByAnotherTool(kept: kept)) }
        if let previous = ClaudeLimitsTap.previous(in: command) {
            return try replacingCommand(in: data, root: root, with: previous)
        }
        root["statusLine"] = nil
        return try serialize(root)
    }

    private static func changedByAnotherTool(kept: URL?) -> String {
        let left = "Claude Code's status line was changed by another tool after TinySift added its step, so it was left alone."
        guard let kept else { return left + " You had no status line before TinySift added one." }
        return left + " Your settings from before that step are in \(kept.path), under statusLine."
    }

    private static func parse(_ data: Data) throws(Failure) -> [String: Any] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure(message: "Claude Code's settings.json is not valid JSON, so it was left alone.")
        }
        return root
    }

    private static func serialize(_ root: [String: Any]) throws(Failure) -> Data {
        try changing { try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) }
    }

    /// `data` with its `statusLine.command` string swapped for `command` and every other byte as it was. When the text does
    /// not spell the key plainly (`commandRange` finds nothing) the file is rewritten from `root` instead.
    private static func replacingCommand(in data: Data, root: [String: Any], with command: String) throws(Failure) -> Data {
        let encoded = try changing { try JSONSerialization.data(withJSONObject: command, options: [.fragmentsAllowed, .withoutEscapingSlashes]) }
        guard let range = commandRange(in: data) else {
            var root = root, status = root["statusLine"] as? [String: Any] ?? [:]
            status["command"] = command
            root["statusLine"] = status
            return try serialize(root)
        }
        var edited = data
        edited.replaceSubrange(range, with: encoded)
        return edited
    }

    /// Where the `statusLine.command` string sits in the text, quotes included: the top-level `statusLine` object's `command`
    /// key, the last one when a key repeats, as `JSON.parse` reads it. Strings are skipped by their quotes and escapes, so a
    /// brace or a key name inside a value never counts; the structural bytes are ASCII, so the scan is byte by byte.
    private static func commandRange(in data: Data) -> Range<Data.Index>? {
        let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\"), colon = UInt8(ascii: ":")
        let blank: Set<UInt8> = [0x20, 0x09, 0x0a, 0x0d]
        var depth = 0, inString = false, escaped = false, inStatusLine = false
        var stringStart = data.startIndex
        var key: [Int: String] = [:]
        var found: Range<Data.Index>?
        for index in data.indices {
            let byte = data[index]
            if inString {
                if escaped { escaped = false; continue }
                if byte == backslash { escaped = true; continue }
                guard byte == quote else { continue }
                inString = false
                let token = stringStart..<data.index(after: index)
                var next = token.upperBound
                while next < data.endIndex, blank.contains(data[next]) { next = data.index(after: next) }
                if next < data.endIndex, data[next] == colon {
                    key[depth] = String(decoding: data[token], as: UTF8.self)
                } else if depth == 2, inStatusLine, key[2] == "\"command\"" {
                    found = token
                }
                continue
            }
            switch byte {
            case quote:
                inString = true
                stringStart = index
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
                if byte == UInt8(ascii: "{"), depth == 2, key[1] == "\"statusLine\"" { inStatusLine = true; key[2] = nil }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if depth == 2 { inStatusLine = false }
                depth -= 1
            default:
                break
            }
        }
        return found
    }

    /// A JSON or file error, as the sentence the user sees.
    private static func changing<T>(_ work: () throws -> T) throws(Failure) -> T {
        do {
            return try work()
        } catch {
            throw Failure(message: "Claude Code's settings could not be changed: \(error.localizedDescription)")
        }
    }

    // MARK: Files

    /// Re-reads the file just before writing, writes through a symlink to its target, and keeps the first copy of what was there.
    static func enable(home: URL) throws(Failure) {
        let file = settingsFile(home).resolvingSymlinksInPath()
        let existing = try contents(of: file)
        guard let updated = try enabled(existing, tapDirectory: limitsDirectory(home)) else { return }
        try changing {
            if let existing { try keepCopy(existing, home: home) }
            try write(updated, to: file)
        }
    }

    /// Restores the user's status line and removes the reading, so turning the tap on again never shows old numbers as live.
    static func disable(home: URL) throws(Failure) {
        let file = settingsFile(home).resolvingSymlinksInPath()
        let copy = backupFile(home)
        let kept = FileManager.default.contents(atPath: copy.path).flatMap { try? parse($0) }?["statusLine"] == nil ? nil : copy
        if let existing = try contents(of: file), let restored = try disabled(existing, kept: kept) {
            try changing { try write(restored, to: file) }
        }
        try? FileManager.default.removeItem(at: limitsDirectory(home).appending(path: ClaudeLimitsTap.fileName))
    }

    /// The file's bytes, or `nil` when there is no file. Any other read error (a file only root may read after `sudo claude`)
    /// refuses: a write would replace a file nobody has looked at, and keep no copy of it.
    private static func contents(of file: URL) throws(Failure) -> Data? {
        do {
            return try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw Failure(message: "Claude Code's settings.json could not be read, so it was left alone.")
        }
    }

    private static func keepCopy(_ data: Data, home: URL) throws {
        let copy = backupFile(home)
        guard !FileManager.default.fileExists(atPath: copy.path) else { return }
        try FileManager.default.createDirectory(at: support(home), withIntermediateDirectories: true)
        try data.write(to: copy, options: .atomic)
    }

    private static func write(_ data: Data, to file: URL) throws {
        let mode = (try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]) as? Int
        try data.write(to: file, options: .atomic)
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path) }
    }
}

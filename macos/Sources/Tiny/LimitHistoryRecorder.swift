import Foundation
import Observation

/// Keeps `LimitHistory` current on the app's own background interval (DA4; SP42): window
/// open or not, because the Claude Code file holds only the latest reading and a history needs the app to look between uses of the
/// Agents screen. It reads the two files the limits tiles read; `ClaudeLimitsTap`'s command is not touched.
@MainActor @Observable
final class LimitHistoryRecorder {
    /// A few minutes: the status line writes every few seconds while Claude Code works, and a window is hours long.
    static let interval: Duration = .seconds(180)
    static let tolerance: Duration = .seconds(30)

    private(set) var history = LimitHistory()
    @ObservationIgnored private let readFiles: @Sendable (Set<AgentTool>) -> [AgentLimitReading]
    /// The tools that are on (AT1): the file of a tool switched off is not read. Set from the settings before each timed read.
    @ObservationIgnored var tools = AgentTool.all

    /// `readFiles` replaces the home folder's two files for a check.
    init(readFiles: @escaping @Sendable (Set<AgentTool>) -> [AgentLimitReading] = { LimitHistoryRecorder.readHome(tools: $0) }) {
        self.readFiles = readFiles
    }

    /// Claude Code's file and the tail of Codex's newest log under `home`: every reading either holds.
    nonisolated static func readHome(_ home: URL = FileManager.default.homeDirectoryForCurrentUser, tools: Set<AgentTool> = AgentTool.all) -> [AgentLimitReading] {
        let claude = ClaudeLimitsSetup.limitsDirectory(home).appending(path: ClaudeLimitsTap.fileName)
        var readings = tools.contains(.codex) ? CodexLimits.recentReadings(in: home.appending(path: ".codex/sessions"), archive: home.appending(path: ".codex/archived_sessions")) : []
        if tools.contains(.claudeCode), case .reading(let reading) = ClaudeLimitsTap.read(claude) { readings.append(reading) }
        return readings
    }

    /// Readings the app saw some other way, such as the tiles' own reads while Agents is open.
    func observe(_ readings: [AgentLimitReading]) {
        guard !readings.isEmpty else { return }
        var next = history
        next.record(readings)
        if next != history { history = next }
    }

    /// Drops `tool`'s readings, so no menu bar figure, alert or run-out is made from a source the user turned off.
    func forget(_ tool: AgentTool) {
        history.forget(tool)
    }

    func readOnce() async {
        let read = readFiles, tools = tools
        observe(await Task.detached(priority: .utility) { read(tools) }.value)
    }

    /// Reads at once and then every `interval` until cancelled. `active` is asked before each read and says no while the Mac sleeps or
    /// the feature is locked, which skips that read and keeps the timer: the answer can change back.
    func run(active: @MainActor () -> Bool) async {
        while !Task.isCancelled {
            if active() { await readOnce() }
            guard (try? await Task.sleep(for: Self.interval, tolerance: Self.tolerance)) != nil else { return }
        }
    }
}
